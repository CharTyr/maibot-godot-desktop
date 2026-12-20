extends Node
class_name ValleyAgentRpcDaemon

const MAX_RPC_BUFFER_BYTES: int = 4 * 1024 * 1024
## Mai Valley v3 (r21) · 异步 JSON-RPC 2.0 / 本地 TCP Socket 守护桥接服务 (37 项方法)
## 核心升级 (r20):
##   1. 在 r19 31 项方法基础上新增 6 项编辑器透视/检视、跨玩家家园串门与实时引擎性能遥测原语 (总计 37 项 JSON-RPC 2.0 方法):
##      - editor.set_xray             : 控制近景遮挡 2x2 Bayer 硬像素棋盘格镂空透视 (auto / front / off + 自定义焦点/半径)
##      - editor.inspect_target       : 锚定已放置资产 (#uid)、参数化建筑或室内房壳并弹出像素引线情境浮动工具条
##      - editor.get_thumbnails_stats : 查询离屏 16x10 正交摄影棚烘焙的 32x32 等轴像素缩略图缓存状态
##      - home.export_bundle          : 一键导出内嵌全部自制 UGC 家具蓝图、功能契约覆写与清单的自包含跨玩家家园包 (mai_valley_home_bundle_v1)
##      - home.visit_bundle           : 无污染安全沙箱热挂载他人家园包 (自动净化 NaN/超限原语并为未知外部资产合成零丢失 3D 像素代理体!)
##      - perf.get_metrics            : 读取 MultiMesh 硬件批渲染压缩比、局部脏矩形增量寻路耗时、零能量休眠光源与几何缓存命中率

var main_ctrl: Control
var scene_loader: ValleySceneLoader
var capability_bus: ValleyCapabilityBus
var world_topology: ValleyWorldTopology
var nav_graph: ValleyNavGraph3D
var sub_viewport: SubViewport
var autonomy_director: ValleyAutonomousLifeDirector = null

var tcp_server: TCPServer
var active_port: int = 0
var is_listening: bool = false

var _clients: Array[Dictionary] = []
var _next_client_id: int = 1
var _bound_actor_signals: Dictionary = {}
var _pending_portal_transitions: Dictionary = {} # char_id_lower -> portal transition job dict
var _defer_events := false
var _deferred_events: Array[Dictionary] = []


func setup(
	p_main: Control,
	p_loader: ValleySceneLoader,
	p_bus: ValleyCapabilityBus,
	p_topo: ValleyWorldTopology,
	p_vp: SubViewport,
	preferred_port: int = 19770,
	p_nav: ValleyNavGraph3D = null,
	enable_director_listener: bool = false
) -> void:
	main_ctrl = p_main
	scene_loader = p_loader
	capability_bus = p_bus
	world_topology = p_topo
	sub_viewport = p_vp
	nav_graph = p_nav

	if capability_bus != null:
		capability_bus.linkage_fired.connect(_on_bus_linkage_fired)
		capability_bus.asset_state_mutated.connect(_on_bus_asset_state_mutated)
		capability_bus.transient_vfx_spawned.connect(_on_bus_vfx_spawned)
	if scene_loader != null:
		scene_loader.structure_changed.connect(_rebind_resident_signals)

	var should_listen: bool = enable_director_listener
	var req_port: int = preferred_port
	var env_p: String = OS.get_environment("MAI_VALLEY_RPC_PORT").strip_edges()
	if not env_p.is_empty():
		should_listen = true
		if env_p.is_valid_int():
			req_port = int(env_p)
	var env_dir: String = OS.get_environment("MAI_VALLEY_DIRECTOR_RPC").strip_edges().to_lower()
	if env_dir in ["1", "true", "yes"]:
		should_listen = true
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--rpc-port="):
			should_listen = true
			var p_str: String = arg.substr("--rpc-port=".length())
			if p_str.is_valid_int():
				req_port = int(p_str)
		elif arg == "--rpc-daemon-test" or arg == "--verify-pipeline" or arg == "--director-rpc" or arg.begins_with("--dev-scene="):
			should_listen = true

	if should_listen:
		_start_listening(req_port)


func start_director_listener(base_port: int = 19770) -> bool:
	if is_listening and tcp_server != null and tcp_server.is_listening():
		return true
	_start_listening(base_port)
	return is_listening


func stop_director_listener() -> void:
	for cd in _clients:
		var peer: StreamPeerTCP = cd["peer"]
		peer.disconnect_from_host()
	_clients.clear()
	if tcp_server != null and tcp_server.is_listening():
		tcp_server.stop()
	is_listening = false
	active_port = 0


func _start_listening(base_port: int) -> void:
	if OS.has_feature("web"):
		is_listening = false
		active_port = 0
		return
	tcp_server = TCPServer.new()
	for offset in range(16):
		var try_p: int = base_port + offset
		var err: int = tcp_server.listen(try_p, "127.0.0.1")
		if err == OK:
			active_port = tcp_server.get_local_port()
			is_listening = true
			_write_endpoint_discovery_files()
			return
	if tcp_server.listen(0, "127.0.0.1") == OK:
		active_port = tcp_server.get_local_port()
		is_listening = true
		_write_endpoint_discovery_files()


func _write_endpoint_discovery_files() -> void:
	var meta: Dictionary = {
		"protocol": "jsonrpc-2.0-ndjson-tcp",
		"host": "127.0.0.1",
		"port": active_port,
		"pid": OS.get_process_id(),
		"engine": "Mai Valley v3 (%s)" % ProjectSettings.get_setting("application/config/version")
	}
	var txt: String = JSON.stringify(meta, "  ", false) + "\n"
	var f_u: FileAccess = FileAccess.open("user://agent_rpc_endpoint.json", FileAccess.WRITE)
	if f_u != null:
		f_u.store_string(txt)
		f_u.close()


func _exit_tree() -> void:
	for cd in _clients:
		var peer: StreamPeerTCP = cd["peer"]
		peer.disconnect_from_host()
	_clients.clear()
	if tcp_server != null and tcp_server.is_listening():
		tcp_server.stop()


func _rebind_resident_signals() -> void:
	if scene_loader == null:
		return
	for act in scene_loader.resident_actors:
		if is_instance_valid(act):
			var iid: int = act.get_instance_id()
			if not _bound_actor_signals.has(iid):
				_bound_actor_signals[iid] = true
				act.move_finished.connect(_on_resident_move_finished)
				act.waypoint_reached.connect(_on_resident_waypoint_reached)
				act.navigation_completed.connect(_on_resident_navigation_completed)
				act.bubble_changed.connect(_on_resident_bubble_changed)
				act.prop_changed.connect(_on_resident_prop_changed)


func _process(_delta: float) -> void:
	poll_once()
	if not _pending_portal_transitions.is_empty():
		var ready_jobs: Array[Dictionary] = []
		var keys: Array = _pending_portal_transitions.keys()
		for ck in keys:
			var job_ref: Dictionary = _pending_portal_transitions[ck]
			var rem_frames: int = int(job_ref.get("wait_frames", 0)) - 1
			if rem_frames <= 0:
				ready_jobs.append(job_ref.duplicate(true))
				_pending_portal_transitions.erase(ck)
			else:
				job_ref["wait_frames"] = rem_frames
		for job in ready_jobs:
			_execute_portal_continuation(job)


func poll_once() -> void:
	if not is_listening or tcp_server == null:
		return

	while tcp_server.is_connection_available():
		var peer: StreamPeerTCP = tcp_server.take_connection()
		if peer != null:
			peer.set_no_delay(true)
			var cid: int = _next_client_id
			_next_client_id += 1
			_clients.append({
				"id": cid,
				"peer": peer,
				"buf": PackedByteArray(),
				"subscribed": false,
				"topics": []
			})

	var dead_indices: Array[int] = []
	for i in range(_clients.size()):
		var cd: Dictionary = _clients[i]
		var peer: StreamPeerTCP = cd["peer"]
		peer.poll()
		var st: int = peer.get_status()
		if st == StreamPeerTCP.STATUS_NONE or st == StreamPeerTCP.STATUS_ERROR:
			dead_indices.append(i)
			continue
		if st != StreamPeerTCP.STATUS_CONNECTED:
			continue
		var avail: int = peer.get_available_bytes()
		if avail > 0:
			var read_cap: int = mini(avail, MAX_RPC_BUFFER_BYTES + 4096)
			var chunk_res: Array = peer.get_partial_data(read_cap)
			if int(chunk_res[0]) == OK:
				var incoming: PackedByteArray = chunk_res[1]
				var cur_buf: PackedByteArray = cd["buf"]
				cur_buf.append_array(incoming)
				var overflowed: bool = false
				while true:
					var nl_idx: int = cur_buf.find(10)
					if nl_idx < 0:
						if cur_buf.size() > MAX_RPC_BUFFER_BYTES:
							overflowed = true
						break
					if nl_idx > MAX_RPC_BUFFER_BYTES:
						overflowed = true
						break
					var line_bytes: PackedByteArray = cur_buf.slice(0, nl_idx)
					cur_buf = cur_buf.slice(nl_idx + 1)
					var line_str: String = line_bytes.get_string_from_utf8().strip_edges()
					if not line_str.is_empty():
						_handle_client_json_line(cd, line_str)
				if overflowed:
					_send_json_to_client(cd, {
						"jsonrpc": "2.0",
						"id": null,
						"error": {
							"code": -32600,
							"message": "RPC stream buffer exceeded 4MB limit",
							"data": {"reason": "rpc_buffer_overflow", "max_bytes": MAX_RPC_BUFFER_BYTES}
						}
					})
					cur_buf.clear()
					cd["buf"] = cur_buf
					peer.disconnect_from_host()
					dead_indices.append(i)
					continue
				cd["buf"] = cur_buf

	for di in range(dead_indices.size() - 1, -1, -1):
		_clients.remove_at(dead_indices[di])


func _send_json_to_client(cd: Dictionary, payload: Variant) -> void:
	var peer: StreamPeerTCP = cd["peer"]
	if peer.get_status() == StreamPeerTCP.STATUS_CONNECTED:
		var raw: PackedByteArray = (JSON.stringify(payload) + "\n").to_utf8_buffer()
		peer.put_data(raw)


static func _is_private_resident_topic(topic: String, params: Dictionary) -> bool:
	if bool(params.get("_private", false)) or bool(params.get("is_private", false)):
		return true
	var t := topic.strip_edges().to_lower()
	if t.begins_with("private_") or t.begins_with("private.") or t.begins_with("resident_private") or t.begins_with("chat."):
		return true
	return t in ["direct_chat", "private_chat", "light_touch", "private_perception", "resident_wake"]


func broadcast_event(topic: String, params: Dictionary) -> void:
	# Never leak private chat or resident-only private perceptions into Director RPC broadcasts.
	if _is_private_resident_topic(topic, params):
		return
	if _defer_events:
		_deferred_events.append({"topic": topic, "params": params.duplicate(true)})
		return
	var notif: Dictionary = {
		"jsonrpc": "2.0",
		"method": "event." + topic,
		"params": params
	}
	for cd in _clients:
		if not bool(cd.get("subscribed", false)):
			continue
		var topics: Array = cd.get("topics", [])
		if topics.has("*") or topics.has(topic) or topics.has("event." + topic):
			_send_json_to_client(cd, notif)


func _on_bus_linkage_fired(link_id: String, source_uid: String, target_uid: String, signal_name: String, action_id: String) -> void:
	broadcast_event("linkage_fired", {
		"link_id": link_id,
		"source_uid": source_uid,
		"target_uid": target_uid,
		"when_signal": signal_name,
		"do_action": action_id,
		"tick_ms": Time.get_ticks_msec()
	})


func _on_bus_asset_state_mutated(inst_uid: String, block_id: String, new_state: Dictionary) -> void:
	broadcast_event("asset_state_mutated", {
		"inst_uid": inst_uid,
		"block_id": block_id,
		"state": new_state.duplicate(true),
		"tick_ms": Time.get_ticks_msec()
	})


func _on_bus_vfx_spawned(vfx_id: String, vfx_kind: String, world_pos: Vector3, radius_m: float) -> void:
	broadcast_event("vfx_spawned", {
		"vfx_id": vfx_id,
		"kind": vfx_kind,
		"pos": [snappedf(world_pos.x, 0.01), snappedf(world_pos.y, 0.01), snappedf(world_pos.z, 0.01)],
		"radius_m": radius_m
	})


func _on_resident_move_finished(char_id: String, final_pos: Vector3, arrived: bool) -> void:
	broadcast_event("resident_move_finished", {
		"char_id": char_id,
		"pos": [snappedf(final_pos.x, 0.01), snappedf(final_pos.y, 0.01), snappedf(final_pos.z, 0.01)],
		"arrived": arrived
	})


func _on_resident_waypoint_reached(char_id: String, wp_idx: int, total_wps: int, pos: Vector3) -> void:
	broadcast_event("resident_waypoint_reached", {
		"char_id": char_id,
		"wp_idx": wp_idx,
		"total_waypoints": total_wps,
		"pos": [snappedf(pos.x, 0.01), snappedf(pos.y, 0.01), snappedf(pos.z, 0.01)]
	})


func _on_resident_bubble_changed(char_id: String, emote_id: String, text_str: String, active: bool) -> void:
	broadcast_event("resident_bubble_changed", {
		"char_id": char_id,
		"emote": emote_id,
		"text": text_str,
		"active": active
	})


func _on_resident_prop_changed(char_id: String, prop_id: String) -> void:
	broadcast_event("resident_prop_changed", {
		"char_id": char_id,
		"equipped_prop": prop_id
	})


func _on_resident_navigation_completed(char_id: String, final_pos: Vector3, arrived: bool, nav_meta: Dictionary) -> void:
	broadcast_event("resident_navigation_completed", {
		"char_id": char_id,
		"pos": [snappedf(final_pos.x, 0.01), snappedf(final_pos.y, 0.01), snappedf(final_pos.z, 0.01)],
		"arrived": arrived,
		"reason": String(nav_meta.get("reason", "")),
		"kind": String(nav_meta.get("kind", "move"))
	})
	if not arrived or nav_meta.is_empty():
		return

	var act: ValleyResidentActor = _find_resident(char_id)
	var kind_s: String = String(nav_meta.get("kind", ""))

	if kind_s == "cross_portal":
		var route_owner: String = String(nav_meta.get("owner", "daemon")).strip_edges().to_lower()
		if not route_owner.is_empty() and route_owner != "daemon":
			return
		var from_sc: String = scene_loader.current_scene_path if scene_loader != null else ""
		var to_sc: String = String(nav_meta.get("portal_to", ""))
		var portal_uid: String = String(nav_meta.get("portal_uid", ""))
		if to_sc.begins_with("guest://"):
			broadcast_event("resident_portal_failed", {"char_id": char_id, "reason": "guest_scene_forbidden"})
			return
		var carried_prop: String = act.equipped_prop_id if act != null else String(nav_meta.get("equip_prop", ""))
		if act != null and act.get_meta("auto_rain_umbrella", false):
			carried_prop = ""
		if not to_sc.is_empty() and main_ctrl != null:
			if not capability_bus.can_use_portal(scene_loader, portal_uid, to_sc):
				broadcast_event("resident_portal_failed", {"char_id": char_id, "reason": "portal_unavailable"})
				return
			if not main_ctrl.call("load_scene_by_path", to_sc, false, portal_uid):
				broadcast_event("resident_portal_failed", {"char_id": char_id, "reason": "scene_load_failed"})
				return
			_rebind_resident_signals()
			var cid_key: String = char_id.strip_edges().to_lower()
			if cid_key.is_empty():
				broadcast_event("resident_portal_failed", {"char_id": char_id, "reason": "missing_char_id"})
				return
			_pending_portal_transitions[cid_key] = {
				"wait_frames": 2,
				"from_scene": from_sc,
				"portal_uid": portal_uid,
				"to_scene": to_sc,
				"char_id": char_id,
				"owner": "daemon",
				"carried_prop": carried_prop,
				"continuation": nav_meta.get("continuation", {})
			}
		return

	if act != null:
		_apply_arrival_post_actions(act, nav_meta)


func _execute_portal_continuation(job: Dictionary) -> void:
	if main_ctrl == null or scene_loader == null:
		return
	var cid: String = String(job.get("char_id", "")).strip_edges()
	if cid.is_empty():
		broadcast_event("resident_portal_failed", {"char_id": "", "reason": "missing_char_id"})
		return
	var to_scene_s: String = String(job.get("to_scene", ""))
	if to_scene_s.begins_with("guest://"):
		broadcast_event("resident_portal_failed", {"char_id": cid, "reason": "guest_scene_forbidden"})
		return
	if scene_loader.current_scene_path != to_scene_s:
		broadcast_event("resident_portal_failed", {"char_id": cid, "reason": "scene_changed"})
		return
	main_ctrl.call("ensure_nav_graph_baked_now")
	var carried_prop: String = String(job.get("carried_prop", ""))
	var cont: Dictionary = job.get("continuation", {})

	var entry_pos: Vector3 = Vector3(0.0, 0.0, 3.6)
	if scene_loader.is_indoor_scene and not scene_loader.room_spec.is_empty():
		var dx: float = RoomShellBuilder.entrance_x(scene_loader.room_spec)
		var hd: float = RoomShellBuilder.front_z(scene_loader.room_spec)
		entry_pos = Vector3(dx, 0.0, hd - 1.05)
		for door in RoomShellBuilder.doors(scene_loader.room_spec):
			if door.target == job.from_scene:
				entry_pos = RoomShellBuilder.room_door_foot(scene_loader.room_spec, door.side)
		if job.portal_uid == "floor_stairs":
			entry_pos = RoomShellBuilder.stair_foot(scene_loader.room_spec)
	elif nav_graph != null and nav_graph.is_baked:
		var portals: Array[Dictionary] = nav_graph.collect_active_scene_portals(scene_loader, Vector3.ZERO)
		for portal in portals:
			if portal.portal_to == job.from_scene:
				entry_pos = portal.approach_pos
				break

	if nav_graph != null and nav_graph.is_baked:
		var e_idx: int = nav_graph.find_nearest_walkable_index(entry_pos, 2.5)
		if e_idx >= 0:
			entry_pos = nav_graph.index_to_world(e_idx)

	var arrived_actor: ValleyResidentActor = scene_loader.ensure_resident_present(
		cid,
		entry_pos,
		float(main_ctrl.get("cam_pitch_deg")),
		float(main_ctrl.get("cam_yaw_deg"))
	)
	_rebind_resident_signals()
	if arrived_actor == null or arrived_actor.char_id != cid:
		broadcast_event("resident_portal_failed", {"char_id": cid, "reason": "missing_resident"})
		return
	if not String(job.from_scene).begins_with("guest://") and not to_scene_s.begins_with("guest://"):
		main_ctrl.world_session.transfer(cid, to_scene_s)
	if not carried_prop.is_empty():
		arrived_actor.equip_handheld_prop(scene_loader.catalog, carried_prop)
	else:
		arrived_actor.unequip_handheld_prop()

	broadcast_event("resident_crossed_portal", {
		"char_id": cid, "from_scene": job.from_scene, "to_scene": job.to_scene,
		"portal_uid": job.portal_uid
	})
	if not cont.is_empty():
		var cont_method: String = String(cont.get("method", "resident.navigate_and_interact"))
		var cont_params: Dictionary = (cont.get("params", {}) as Dictionary).duplicate(true)
		cont_params.erase("target_scene")
		var next_leg := _execute_method({"id": 0}, cont_method, cont_params)
		if not next_leg.get("ok", false):
			broadcast_event("resident_continuation_failed", {"char_id": cid, "result": next_leg})


func _apply_arrival_post_actions(act: ValleyResidentActor, meta: Dictionary) -> void:
	if act == null or scene_loader == null:
		return
	var eq_p: String = String(meta.get("equip_prop", ""))
	if not eq_p.is_empty():
		act.equip_handheld_prop(scene_loader.catalog, eq_p)

	var t_uid: String = String(meta.get("target_uid", ""))
	var action_req: String = String(meta.get("action", ""))
	var interacted_ok: bool = false
	var chosen_action: String = action_req

	if not t_uid.is_empty():
		var rec: Dictionary = scene_loader.find_record_by_uid(t_uid)
		if not rec.is_empty():
			var inst: Node3D = rec.get("node", null)
			var reach_ok := scene_loader.can_reach_interaction(act.current_anchor_pos, rec, meta.get("approach_pos", act.current_anchor_pos))
			if reach_ok and meta.has("target_transform") and (
				inst.get_instance_id() != meta.target_iid or inst.global_transform != meta.target_transform):
				reach_ok = false
			var seat_try: Dictionary = meta.get("seat_info", {}) if reach_ok else {}
			if reach_ok and seat_try.is_empty():
				seat_try = scene_loader.find_nearest_seat_anchor(inst.global_position, INF, true, act, inst)
			if seat_try.get("seat_node") != inst or scene_loader._is_seat_uid_occupied(seat_try.get("socket_uid", ""), act):
				seat_try = {}
			if reach_ok and (action_req == "auto" or action_req == "sit" or action_req.is_empty()) and bool(seat_try.get("found", false)):
				act.sit_at_socket(seat_try, bool(meta.get("instant_interact", false)))
				if capability_bus != null and act.occupied_seat_node != null:
					capability_bus.notify_seat_occupancy(scene_loader, act.occupied_seat_node, true, act.char_id)
				interacted_ok = true
				chosen_action = "sit"
			elif reach_ok and capability_bus != null and action_req != "sit" and not meta.has("reserved_socket"):
				var do_act: String = action_req
				if do_act.is_empty() or do_act == "auto":
					var cap_acts: Array = (rec.get("capabilities", {}) as Dictionary).get("actions", [])
					do_act = String((cap_acts[0] as Dictionary).get("id", "interact")) if not cap_acts.is_empty() else "interact"
				var args_d: Dictionary = meta.get("action_args", {}) if meta.get("action_args", null) is Dictionary else {}
				interacted_ok = capability_bus.invoke_asset_action(scene_loader, t_uid, do_act, args_d, 0)
				chosen_action = do_act

	var em_s: String = String(meta.get("arrival_emote", ""))
	var tx_s: String = String(meta.get("arrival_text", ""))
	var dur_s: float = float(meta.get("bubble_duration_s", 8.0))
	var sty_s: String = String(meta.get("bubble_style", ""))
	if not em_s.is_empty() or not tx_s.is_empty():
		act.show_pixel_bubble(em_s, tx_s, dur_s, sty_s)

	if not t_uid.is_empty():
		broadcast_event("resident_interaction_completed", {
			"char_id": act.char_id,
			"target_uid": t_uid,
			"action": chosen_action,
			"ok": interacted_ok,
			"seated": act.is_seated_or_seating(),
			"equipped_prop": act.equipped_prop_id
		})


func _handle_client_json_line(cd: Dictionary, line_str: String) -> void:
	var parsed: Variant = JSON.parse_string(line_str)
	if parsed is Array:
		var batch_out: Array = []
		for req_v in parsed:
			if req_v is Dictionary:
				var r_one: Dictionary = _dispatch_single_rpc(cd, req_v)
				if not r_one.is_empty():
					batch_out.append(r_one)
		if not batch_out.is_empty():
			_send_json_to_client(cd, batch_out)
	elif parsed is Dictionary:
		var resp: Dictionary = _dispatch_single_rpc(cd, parsed)
		if not resp.is_empty():
			_send_json_to_client(cd, resp)
	else:
		_send_json_to_client(cd, {
			"jsonrpc": "2.0",
			"id": null,
			"error": {"code": -32700, "message": "Parse error: invalid JSON"}
		})


func _dispatch_single_rpc(cd: Dictionary, req: Dictionary) -> Dictionary:
	var has_id: bool = req.has("id")
	var req_id: Variant = req.get("id", null)
	var method: String = String(req.get("method", ""))
	var params: Dictionary = req.get("params", {}) if req.get("params", null) is Dictionary else {}

	var res: Dictionary = _execute_method(cd, method, params)
	if not has_id:
		return {}
	if res.has("_rpc_error"):
		return {
			"jsonrpc": "2.0",
			"id": req_id,
			"error": res["_rpc_error"]
		}
	return {
		"jsonrpc": "2.0",
		"id": req_id,
		"result": res
	}


func _notify_autonomy_override(act: ValleyResidentActor, hold_sec: float = 18.0) -> void:
	if act != null and autonomy_director != null:
		autonomy_director.notify_external_override(act.char_id, hold_sec)


func _find_resident(char_id: String) -> ValleyResidentActor:
	if scene_loader == null:
		return null
	var want: String = char_id.to_lower().strip_edges()
	for act in scene_loader.resident_actors:
		if is_instance_valid(act) and (want.is_empty() or act.char_id.to_lower() == want):
			return act
	return null


static func _is_non_finite_token(v: Variant) -> bool:
	if v is float:
		var fv: float = float(v)
		return is_nan(fv) or is_inf(fv)
	if v is String:
		var sl: String = (v as String).strip_edges().to_lower()
		return sl in ["nan", "+nan", "-nan", "inf", "+inf", "-inf", "infinity", "+infinity", "-infinity"]
	return false


static func _contains_non_finite_value(v: Variant, depth: int = 0) -> bool:
	if depth > 14:
		return false
	if _is_non_finite_token(v):
		return true
	if v is Vector2:
		var v2: Vector2 = v
		return not (is_finite(v2.x) and is_finite(v2.y))
	if v is Vector3:
		var v3: Vector3 = v
		return not (is_finite(v3.x) and is_finite(v3.y) and is_finite(v3.z))
	if v is Array:
		for elem in (v as Array):
			if _contains_non_finite_value(elem, depth + 1):
				return true
	elif v is Dictionary:
		var dict_v: Dictionary = v
		for dk in dict_v.keys():
			if _contains_non_finite_value(dict_v[dk], depth + 1):
				return true
	return false


static func _arr_to_vec3(a: Variant, def_v: Vector3 = Vector3.ZERO) -> Vector3:
	if a is Array and (a as Array).size() >= 3:
		var ar: Array = a
		if (ar[0] is float or ar[0] is int) and (ar[1] is float or ar[1] is int) and (ar[2] is float or ar[2] is int):
			var fx: float = float(ar[0])
			var fy: float = float(ar[1])
			var fz: float = float(ar[2])
			if is_finite(fx) and is_finite(fy) and is_finite(fz):
				return Vector3(fx, fy, fz)
	return def_v


static func _is_safe_virtual_subpath(rel_path: String) -> bool:
	if rel_path.is_empty() or rel_path.ends_with("/") or "\\" in rel_path:
		return false
	for ci in range(rel_path.length()):
		if rel_path.unicode_at(ci) == 0:
			return false
	var segs: PackedStringArray = rel_path.split("/")
	for seg in segs:
		if seg.is_empty() or seg == "." or seg == "..":
			return false
	return true


static func _is_safe_export_user_path(raw_path: String) -> bool:
	var p: String = raw_path.strip_edges()
	if not p.begins_with("user://"):
		return false
	return _is_safe_virtual_subpath(p.substr("user://".length()))


static func _is_safe_visit_bundle_path(raw_path: String) -> bool:
	var p: String = raw_path.strip_edges()
	if p.begins_with("user://"):
		return _is_safe_virtual_subpath(p.substr("user://".length()))
	if p.begins_with("res://"):
		return _is_safe_virtual_subpath(p.substr("res://".length()))
	return false


static func _vec3_arr_to_json(pts: Array[Vector3]) -> Array:
	var out: Array = []
	for p in pts:
		out.append([snappedf(p.x, 0.01), snappedf(p.y, 0.01), snappedf(p.z, 0.01)])
	return out


func _ensure_nav_baked() -> void:
	if main_ctrl != null and main_ctrl.has_method("ensure_nav_graph_baked_now"):
		main_ctrl.call("ensure_nav_graph_baked_now")


func _on_room_floor(block_id: String, pos: Vector3) -> bool:
	if not scene_loader.is_indoor_scene or not scene_loader.catalog.has_block(block_id):
		return true
	return scene_loader.catalog.get_block(block_id).get("mount", "ground") != "ground" or scene_loader.contains_floor_point(pos)


func _get_workbench() -> SummerhouseWorkbench:
	if main_ctrl != null:
		var wb: Variant = main_ctrl.get("workbench")
		if wb is SummerhouseWorkbench:
			return wb as SummerhouseWorkbench
	return null


func _stand_up_actor_if_needed(act: ValleyResidentActor) -> void:
	if act.is_seated_or_seating():
		var ps: Node3D = act.occupied_seat_node
		act.stand_up_to(act.last_stand_pos, true)
		if capability_bus != null and ps != null:
			capability_bus.notify_seat_occupancy(scene_loader, ps, false, act.char_id)


func _execute_method(cd: Dictionary, method: String, params: Dictionary) -> Dictionary:
	if method != "home.visit_bundle" and _contains_non_finite_value(params):
		return {"ok": false, "reason": "non_finite_number"}
	var world_3d: World3D = sub_viewport.find_world_3d() if sub_viewport != null else null
	_rebind_resident_signals()

	match method:
		"rpc.ping":
			return {
				"pong": true,
				"engine": "Mai Valley v3 (%s)" % ProjectSettings.get_setting("application/config/version"),
				"port": active_port,
				"scene_path": scene_loader.current_scene_path if scene_loader != null else "",
				"solar_hour": float(main_ctrl.get("solar_hour")) if main_ctrl != null else 10.5,
				"uptime_ms": Time.get_ticks_msec()
			}

		"rpc.describe":
			return {
				"protocol": "jsonrpc-2.0-ndjson-tcp",
				"engine": "Mai Valley v3 (%s)" % ProjectSettings.get_setting("application/config/version"),
				"home_bundle_schema": ValleyHomePackage.SCHEMA_ID,
				"supported_home_bundle_schemas": ValleyHomePackage.SUPPORTED_SCHEMAS,
				"port": active_port,
				"physics_layers": ValleyPhysicsContract.describe_layers(),
				"supported_emotes": ValleyPropForge.list_supported_emotes(),
				"supported_props": ValleyPropForge.list_supported_props(),
				"catalog_block_count": scene_loader.catalog.blocks.size() if (scene_loader != null and scene_loader.catalog != null) else 0,
				"scenes": world_topology.scenes if world_topology != null else [],
				"formal_scenes": world_topology.formal_scenes if world_topology != null else [],
				"world_mode": String(main_ctrl.world_session.world_mode) if (main_ctrl != null and main_ctrl.get("world_session") != null) else "formal",
				"methods": [
					"rpc.ping", "rpc.describe", "events.subscribe", "events.unsubscribe",
					"world.get_snapshot", "world.query_spatial", "world.emit_custom_event",
					"nav.get_stats", "nav.rebake", "nav.find_path",
					"asset.invoke_action", "asset.patch_capabilities", "asset.add_link",
					"asset.spawn", "asset.transform", "asset.remove", "asset.mutate_ugc", "asset.list_surface_planes", "asset.place_on_surface",
					"building.spawn", "building.update_spec",
					"blueprint.list", "blueprint.get", "blueprint.lint", "blueprint.register", "blueprint.preview_thumbnail",
					"editor.undo", "editor.redo", "editor.set_xray", "editor.inspect_target", "editor.get_thumbnails_stats",
					"room.paint_floor_zone", "room.paint_wall_zone", "room.clear_zones", "room.mount_window",
					"autonomy.get_status", "autonomy.set_enabled", "autonomy.list_affordances", "autonomy.step_now",
					"home.export_bundle", "home.visit_bundle", "cas.has_blobs", "cas.put_blobs", "cas.stats", "perf.get_metrics",
					"resident.move_to", "resident.navigate_to", "resident.navigate_and_interact",
					"resident.emote", "resident.equip_prop", "resident.unequip_prop",
					"resident.sit", "resident.stand", "resident.hop",
					"resident.list_catalog", "resident.validate_pack", "resident.register_custom", "resident.spawn",
					"item.list", "item.get", "item.spawn_on_surface", "item.pickup",
					"item.stow", "item.take_from_backpack", "item.place_on_surface",
					"item.set_reading_progress", "item.move_in_backpack", "item.sort_backpack",
					"journal.list",
					"vfx.spawn_transient", "scene.switch", "scene.set_environment", "scene.set_solar_hour",
					"nature.get_status", "nature.set_mode"
				]
			}

		"events.subscribe":
			var t_arr: Array = params.get("topics", ["*"]) if params.get("topics", null) is Array else ["*"]
			if t_arr.is_empty():
				t_arr = ["*"]
			cd["subscribed"] = true
			cd["topics"] = t_arr.duplicate()
			return {"subscribed": true, "client_id": cd["id"], "topics": cd["topics"]}

		"events.unsubscribe":
			cd["subscribed"] = false
			cd["topics"] = []
			return {"subscribed": false, "client_id": cd["id"]}

		"world.get_snapshot":
			if capability_bus == null or scene_loader == null:
				return {"_rpc_error": {"code": -32603, "message": "Scene loader not ready"}}
			_ensure_nav_baked()
			var snap_d: Dictionary = capability_bus.export_agent_world_snapshot(scene_loader, bool(params.get("persist_file", false)))
			if nav_graph != null:
				snap_d["nav_graph"] = nav_graph.get_stats()
			if main_ctrl != null:
				snap_d["solar_hour"] = float(main_ctrl.get("solar_hour"))
				if main_ctrl.get("nature") != null:
					snap_d["nature"] = main_ctrl.nature.get_status_snapshot()
			var wb_s: SummerhouseWorkbench = _get_workbench()
			if wb_s != null:
				snap_d["editor_history"] = wb_s.get_history_counts()
				snap_d["thumbnails"] = wb_s.get_thumbnails_stats()
			if scene_loader.catalog != null:
				snap_d["xray_state"] = scene_loader.catalog.get_xray_state()
			snap_d["world"] = main_ctrl.world_session.status()
			if not params.get("include_assets", true):
				snap_d.erase("assets")
			return snap_d

		"perf.get_metrics":
			if scene_loader == null:
				return {"_rpc_error": {"code": -32603, "message": "Scene loader not ready"}}
			if params.has("multimesh_batching"):
				scene_loader.set_multimesh_batching_enabled(bool(params["multimesh_batching"]))
			var pm: Dictionary = scene_loader.get_perf_metrics()
			if nav_graph != null:
				pm["nav_graph"] = nav_graph.get_stats()
			if main_ctrl != null and main_ctrl.get("terrain_grid") != null:
				var tg: ValleyTerrainGrid = main_ctrl.get("terrain_grid")
				pm["terrain_grid_active"] = tg.is_active
				pm["terrain_compound_bodies"] = 3 if tg.is_active else 0
			if main_ctrl != null and main_ctrl.get("weather_system") != null:
				var ws: ValleyWeatherSystem = main_ctrl.get("weather_system")
				pm["weather_cpu_process_enabled"] = ws.is_processing()
			var wb_p: SummerhouseWorkbench = _get_workbench()
			if wb_p != null:
				pm["thumbnails"] = wb_p.get_thumbnails_stats()
			if sub_viewport != null:
				var vp_rid: RID = sub_viewport.get_viewport_rid()
				pm["viewport_draw_calls_in_frame"] = RenderingServer.viewport_get_render_info(
					vp_rid,
					RenderingServer.VIEWPORT_RENDER_INFO_TYPE_VISIBLE,
					RenderingServer.VIEWPORT_RENDER_INFO_DRAW_CALLS_IN_FRAME
				)
				pm["viewport_objects_in_frame"] = RenderingServer.viewport_get_render_info(
					vp_rid,
					RenderingServer.VIEWPORT_RENDER_INFO_TYPE_VISIBLE,
					RenderingServer.VIEWPORT_RENDER_INFO_OBJECTS_IN_FRAME
				)
			return pm

		"home.export_bundle":
			if scene_loader == null or scene_loader.catalog == null:
				return {"_rpc_error": {"code": -32603, "message": "Scene loader not ready"}}
			var owner_meta: Dictionary = params.get("owner", {}) if params.get("owner", null) is Dictionary else {}
			var bundle_ver: int = 1 if int(params.get("version", 2)) == 1 else 2
			var inc_blobs: bool = bool(params.get("include_blobs", true))
			var bundle: Dictionary = ValleyHomePackage.export_portable_home_bundle(
				scene_loader, scene_loader.catalog, owner_meta, bundle_ver, inc_blobs
			)
			var save_path: String = String(params.get("save_path", "")).strip_edges()
			if not save_path.is_empty():
				if not _is_safe_export_user_path(save_path):
					return {"ok": false, "reason": "export_failed", "saved_to": ""}
				var base_dir_u: String = save_path.get_base_dir()
				if base_dir_u != "user://" and base_dir_u.begins_with("user://"):
					DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(base_dir_u))
				if not ValleySceneLoader.write_json_file(save_path, bundle):
					return {"ok": false, "reason": "export_failed", "saved_to": ""}
			if bool(params.get("summary_only", false)):
				return {
					"ok": true,
					"schema": bundle["schema"],
					"owner": bundle["owner"],
					"stats": bundle["stats"],
					"saved_to": save_path
				}
			return bundle

		"home.visit_bundle":
			if main_ctrl == null or not main_ctrl.has_method("visit_home_bundle_dict"):
				return {"_rpc_error": {"code": -32603, "message": "Main controller visit API not ready"}}
			var payload_b: Dictionary = {}
			if params.get("bundle", null) is Dictionary:
				payload_b = params["bundle"]
			elif params.has("bundle_path"):
				var bp_str: String = String(params["bundle_path"]).strip_edges()
				if not _is_safe_visit_bundle_path(bp_str):
					return {"ok": false, "reason": "unsafe_bundle_path", "msg": "Unsafe bundle_path rejected: " + bp_str}
				if not FileAccess.file_exists(bp_str):
					return {"ok": false, "msg": "Bundle file not found: " + bp_str}
				var parsed_b: Variant = JSON.parse_string(FileAccess.get_file_as_string(bp_str))
				if not (parsed_b is Dictionary):
					return {"ok": false, "msg": "Invalid bundle JSON: " + bp_str}
				payload_b = parsed_b
			else:
				return {"ok": false, "msg": "Provide either 'bundle' dict or 'bundle_path'"}

			var persist_flag: bool = bool(params.get("persist_custom_blueprints", false))
			if bool(params.get("progressive_hydration", false)):
				payload_b = payload_b.duplicate(false)
				payload_b["progressive_hydration"] = true
			var visit_res: Dictionary = main_ctrl.call("visit_home_bundle_dict", payload_b, persist_flag)
			if not visit_res.get("ok", false):
				return visit_res
			_rebind_resident_signals()
			var wb_v: SummerhouseWorkbench = _get_workbench()
			if wb_v != null and wb_v.thumb_baker != null and bool(params.get("bake_new_thumbnails", false)):
				wb_v.thumb_baker.queue_bake_items(visit_res.get("registered_blueprints", []))
			broadcast_event("guest_home_visited", {
				"scene_path": scene_loader.current_scene_path,
				"spawned_blocks": visit_res.get("spawned_blocks", 0),
				"registered_blueprints": visit_res.get("registered_blueprints", []),
				"synthesized_proxies": visit_res.get("synthesized_proxies", []),
				"cas_hits": visit_res.get("cas_hits", 0),
				"cas_misses": visit_res.get("cas_misses", 0)
			})
			return visit_res

		"cas.has_blobs":
			var hashes_in: Variant = params.get("cas_hashes", [])
			if not (hashes_in is Array):
				return {"_rpc_error": {"code": -32602, "message": "'cas_hashes' must be an array of sha256 strings"}}
			var cas_h: ValleyCasStore = ValleyCasStore.get_shared()
			var missing_arr: Array[String] = cas_h.find_missing(hashes_in as Array)
			var present_arr: Array[String] = []
			for hv in (hashes_in as Array):
				var nh: String = String(hv).strip_edges().to_lower()
				if ValleyCasStore.is_valid_cas_hash(nh) and not missing_arr.has(nh) and not present_arr.has(nh):
					present_arr.append(nh)
			return {
				"ok": true,
				"missing": missing_arr,
				"present": present_arr,
				"missing_count": missing_arr.size()
			}

		"cas.put_blobs":
			var blobs_in: Variant = params.get("blobs", null)
			if not (blobs_in is Dictionary):
				return {"_rpc_error": {"code": -32602, "message": "'blobs' must be a dictionary keyed by sha256:..."}}
			var cas_p: ValleyCasStore = ValleyCasStore.get_shared()
			var persist_d: bool = bool(params.get("persist_disk", true))
			var defer_h: bool = bool(params.get("defer_hydration", true))
			var put_res: Dictionary = cas_p.put_blobs_batch(blobs_in as Dictionary, persist_d)
			if scene_loader != null and put_res.get("accepted", null) is Array and not (put_res["accepted"] as Array).is_empty():
				var hyd_res: Dictionary = scene_loader.notify_cas_blobs_arrived(put_res["accepted"] as Array, defer_h)
				put_res["hydration"] = hyd_res
			return put_res

		"cas.stats":
			return ValleyCasStore.get_shared().get_stats().merged({"ok": true})

		"nav.get_stats":
			_ensure_nav_baked()
			return nav_graph.get_stats() if nav_graph != null else {"baked": false}

		"nav.rebake":
			if main_ctrl != null and main_ctrl.has_method("rebake_nav_graph_now"):
				return main_ctrl.call("rebake_nav_graph_now", float(params.get("step_m", ValleyNavGraph3D.DEFAULT_STEP_M)))
			return {"baked": false}

		"nav.find_path":
			_ensure_nav_baked()
			if nav_graph == null:
				return {"ok": false, "reason": "nav_graph_missing"}
			for key in ["from", "to"]:
				var point: Variant = params.get(key)
				if not point is Array or point.size() != 3:
					return {"ok":false,"reason":"invalid_endpoint","field":key}
				for coord in point:
					if not (coord is int or coord is float) or not is_finite(float(coord)):
						return {"ok":false,"reason":"invalid_endpoint","field":key}
			var p_start := _arr_to_vec3(params["from"])
			var p_goal := _arr_to_vec3(params["to"])
			var smooth_f: bool = bool(params.get("smooth", true))
			var path_res: Dictionary = nav_graph.find_path_world(world_3d, p_start, p_goal, smooth_f)
			var wps_v3: Array[Vector3] = []
			for wv in path_res.get("waypoints", []):
				wps_v3.append(wv as Vector3)
			var out_p: Dictionary = path_res.duplicate(false)
			out_p["waypoints"] = _vec3_arr_to_json(wps_v3)
			return out_p

		"world.query_spatial":
			var op: String = String(params.get("op", "los_check"))
			if op == "los_check":
				var p_from: Vector3 = _arr_to_vec3(params.get("from", [0, 1.5, 0]))
				var p_to: Vector3 = _arr_to_vec3(params.get("to", [0, 1.5, 5]))
				var respect_smoke: bool = bool(params.get("respect_smoke", true))
				return ValleyPhysicsContract.raycast_los(world_3d, p_from, p_to, respect_smoke)
			elif op == "sphere_query":
				var ctr: Vector3 = _arr_to_vec3(params.get("center", [0, 0.5, 0]))
				var rad: float = float(params.get("radius_m", 3.5))
				return {"entities": ValleyPhysicsContract.query_sphere_entities(world_3d, ctr, rad)}
			elif op == "ground_height":
				return ValleyPhysicsContract.query_walkable_height(
					world_3d,
					float(params.get("x", 0.0)),
					float(params.get("z", 0.0)),
					float(params.get("ref_y", 2.0))
				)
			return {"_rpc_error": {"code": -32602, "message": "Unknown spatial op: " + op}}

		"asset.invoke_action":
			var t_uid: String = String(params.get("target_uid", ""))
			var act_id: String = String(params.get("action", "interact"))
			var args_d: Dictionary = params.get("args", {}) if params.get("args", null) is Dictionary else {}
			if params.has("request_id"):
				if not params.request_id is String:
					return {"ok": false, "reason": "invalid_request_id"}
				if main_ctrl.workbench.grabbed_node != null:
					return {"ok": false, "reason": "finish_placement_first"}
				# Publish effects only once the world and its receipt commit together.
				_defer_events = true
				var receipt: Dictionary = main_ctrl.world_session.settle_asset(
					scene_loader, main_ctrl.solar_hour, params.request_id, t_uid, act_id, args_d)
				_defer_events = false
				if receipt.ok and not receipt.get("replayed", false):
					for event in _deferred_events:
						event.params["request_id"] = params.request_id
						broadcast_event(event.topic, event.params)
					broadcast_event("action_settled", receipt)
				_deferred_events.clear()
				return receipt
			var ok_i: bool = capability_bus.invoke_asset_action(scene_loader, t_uid, act_id, args_d, 0)
			var rec_after: Dictionary = scene_loader.find_record_by_uid(t_uid)
			var st_after: Dictionary = ((rec_after.get("capabilities", {}) as Dictionary).get("state", {}) as Dictionary).duplicate(true)
			return {"ok": ok_i, "target_uid": t_uid, "action": act_id, "state": st_after}

		"asset.patch_capabilities":
			return capability_bus.apply_agent_functional_patch(scene_loader, params)

		"asset.add_link":
			var s_uid: String = String(params.get("source_uid", ""))
			var tg_uid: String = String(params.get("target_uid", ""))
			if params.has("when_signal") and params.has("do_action"):
				var lid: String = String(params.get("id", "lnk_rpc_%d" % (capability_bus.asset_links.size() + 1)))
				var lnk: Dictionary = {
					"id": lid,
					"label": "%s -> %s" % [String(params["when_signal"]), String(params["do_action"])],
					"source_uid": s_uid,
					"when_signal": String(params["when_signal"]),
					"condition": params.get("condition", {}),
					"target_uid": tg_uid,
					"do_action": String(params["do_action"])
				}
				capability_bus.asset_links.append(lnk)
				capability_bus.link_pulse_timers[lid] = 1.6
				return {"ok": true, "link": lnk}
			return capability_bus.add_or_toggle_smart_link(scene_loader, s_uid, tg_uid)

		"asset.spawn":
			var spawn_entry: Dictionary = params.duplicate(true)
			spawn_entry.erase("surface_binding")
			if not spawn_entry.has("id") and spawn_entry.has("block_id"):
				spawn_entry["id"] = String(spawn_entry["block_id"])
			if not _on_room_floor(String(spawn_entry.get("id", "")), _arr_to_vec3(spawn_entry.get("pos", []), Vector3.ZERO)):
				return {"ok": false, "reason": "outside_room"}
			var n_inst: Node3D = scene_loader.spawn_block_from_entry(spawn_entry, bool(params.get("pop_tween", true)))
			if n_inst == null or not n_inst.has_meta("record_ref"):
				return {"ok": false, "msg": "Failed to spawn block: " + String(spawn_entry.get("id", ""))}
			var rec_s: Dictionary = n_inst.get_meta("record_ref")
			var uid_s: String = String((rec_s["data"] as Dictionary).get("inst_uid", ""))
			capability_bus._persist_and_apply_effectors(scene_loader, rec_s, "none")
			var wb_sp: SummerhouseWorkbench = _get_workbench()
			if wb_sp != null and bool(params.get("record_undo", true)):
				wb_sp._push_history({
					"op": "place",
					"inst_uid": uid_s,
					"bundle": {"entry": (rec_s["data"] as Dictionary).duplicate(true), "detached_links": []}
				})
			broadcast_event("asset_spawned", {"inst_uid": uid_s, "block_id": String(spawn_entry.get("id", ""))})
			return {"ok": true, "inst_uid": uid_s, "data": rec_s["data"]}

		"asset.transform":
			var tr_uid: String = String(params.get("inst_uid", ""))
			var rec_tr: Dictionary = scene_loader.find_record_by_uid(tr_uid)
			if rec_tr.is_empty():
				return {"ok": false, "msg": "Asset uid not found: " + tr_uid}
			var inst_tr: Node3D = rec_tr["node"]
			var d_tr: Dictionary = rec_tr["data"]
			var new_p: Vector3 = _arr_to_vec3(params.get("pos", d_tr.get("pos", [0, 0, 0])), inst_tr.position)
			var new_rot: float = float(params.get("rot_y", d_tr.get("rot_y", 0.0)))
			var new_mir: bool = bool(params.get("mirror_x", d_tr.get("mirror_x", false)))
			if not _on_room_floor(d_tr.id, new_p):
				return {"ok": false, "reason": "outside_room"}
			var wb_tr: SummerhouseWorkbench = _get_workbench()
			var tr_res: Dictionary = {}
			if wb_tr != null:
				tr_res = wb_tr.execute_nondestructive_transform(tr_uid, new_p, new_rot, new_mir, bool(params.get("record_undo", true)))
			else:
				tr_res = scene_loader.transform_placed_block(inst_tr, new_p, new_rot, new_mir)
			if not tr_res.get("ok", false):
				return tr_res
			broadcast_event("asset_transformed", {
				"inst_uid": tr_uid,
				"pos": [snappedf(new_p.x, 0.01), snappedf(new_p.y, 0.01), snappedf(new_p.z, 0.01)],
				"rot_y": new_rot,
				"preserved_links": int(tr_res.get("preserved_links", 0))
			})
			return tr_res

		"asset.remove":
			var rem_u: String = String(params.get("inst_uid", ""))
			var wb_rm: SummerhouseWorkbench = _get_workbench()
			if wb_rm != null and bool(params.get("record_undo", true)):
				return wb_rm.delete_asset_by_uid_with_history(rem_u)
			var rec_r: Dictionary = scene_loader.find_record_by_uid(rem_u)
			if rec_r.is_empty():
				return {"ok": false, "msg": "Asset uid not found: " + rem_u}
			var removed: Dictionary = scene_loader.remove_block_node(rec_r["node"])
			return {"ok": not removed.is_empty(), "removed": removed}

		"asset.list_surface_planes":
			if scene_loader == null:
				return {"_rpc_error": {"code": -32603, "message": "Scene loader not ready"}}
			var sp_uid: String = String(params.get("inst_uid", params.get("host_uid", ""))).strip_edges()
			var rec_sp: Dictionary = scene_loader.find_record_by_uid(sp_uid)
			if rec_sp.is_empty():
				return {"ok": false, "msg": "Host asset uid not found: " + sp_uid}
			var planes_w: Array[Dictionary] = scene_loader.list_world_surface_planes_for_uid(sp_uid)
			return {"ok": true, "host_uid": sp_uid, "count": planes_w.size(), "surface_planes": planes_w}

		"asset.place_on_surface":
			if scene_loader == null or scene_loader.catalog == null:
				return {"_rpc_error": {"code": -32603, "message": "Scene loader not ready"}}
			var host_uid: String = String(params.get("host_uid", "")).strip_edges()
			var rec_host: Dictionary = scene_loader.find_record_by_uid(host_uid)
			if rec_host.is_empty() or not is_instance_valid(rec_host.get("node", null)):
				return {"ok": false, "msg": "Host asset uid not found: " + host_uid}
			var planes_h: Array[Dictionary] = scene_loader.get_record_local_surface_planes(rec_host)
			if planes_h.is_empty():
				return {"ok": false, "msg": "Asset has no available surface_planes: " + host_uid}
			var chosen_idx: int = planes_h.size() - 1
			if params.has("plane_id"):
				chosen_idx = -1
				var want_pid: String = String(params["plane_id"])
				for pi in range(planes_h.size()):
					if String(planes_h[pi].get("id", "")) == want_pid:
						chosen_idx = pi
						break
			elif params.has("plane_index"):
				var index_value: Variant = params["plane_index"]
				if not (index_value is int or index_value is float) or float(index_value) != floorf(float(index_value)):
					return {"ok": false, "reason": "invalid_plane"}
				var req_idx: int = int(index_value)
				if req_idx < 0:
					req_idx = planes_h.size() + req_idx
				chosen_idx = req_idx
			if chosen_idx < 0 or chosen_idx >= planes_h.size():
				return {"ok": false, "reason": "invalid_plane", "msg": "Unknown plane on " + host_uid}
			var pl_d: Dictionary = planes_h[chosen_idx]
			var min_lx: float = float(pl_d.get("min_x", -0.3))
			var max_lx: float = float(pl_d.get("max_x",  0.3))
			var min_lz: float = float(pl_d.get("min_z", -0.25))
			var max_lz: float = float(pl_d.get("max_z",  0.25))
			for key in ["local_x", "local_z", "rot_y_rel"]:
				var number: Variant = params.get(key, 0)
				if not (number is int or number is float) or not is_finite(float(number)):
					return {"ok": false, "reason": "invalid_coordinate", "field": key}
			var lx_use := float(params.get("local_x", (min_lx + max_lx) * 0.5))
			var lz_use := float(params.get("local_z", (min_lz + max_lz) * 0.5))
			if not is_finite(lx_use) or not is_finite(lz_use) or lx_use < min_lx or lx_use > max_lx or lz_use < min_lz or lz_use > max_lz:
				return {"ok": false, "reason": "outside_surface"}
			var link := {"host_uid": host_uid, "plane_id": pl_d.id, "local_x": lx_use, "local_z": lz_use,
				"rot_y_rel": float(params.get("rot_y_rel", 0)), "mirror_rel": bool(params.get("mirror_x", false))}
			if scene_loader.surface_slot_taken(link):
				return {"ok": false, "reason": "surface_occupied", "msg": "Position already occupied"}
			var pose := ValleySceneLoader.surface_pose(rec_host, link, pl_d)
			var w_pos: Vector3 = pose.pos
			var prop_id: String = String(params.get("id", params.get("block_id", ""))).strip_edges()
			var prop_entry: Dictionary = {
				"id": prop_id,
				"pos": [snappedf(w_pos.x, 0.001), snappedf(w_pos.y, 0.001), snappedf(w_pos.z, 0.001)],
				"rot_y": pose.rot_y,
				"surface_binding": link,
				"variant": String(params.get("variant", "default")),
				"mirror_x": pose.mirror_x
			}
			if params.has("inst_uid"):
				prop_entry["inst_uid"] = String(params["inst_uid"])
			if params.has("ugc_seed"):
				prop_entry["ugc_seed"] = int(params["ugc_seed"])
			if params.get("ugc_params", null) is Dictionary:
				prop_entry["ugc_params"] = (params["ugc_params"] as Dictionary).duplicate(true)
			var p_inst: Node3D = scene_loader.spawn_block_from_entry(prop_entry, bool(params.get("pop_tween", true)))
			if p_inst == null or not p_inst.has_meta("record_ref"):
				return {"ok": false, "msg": "Failed to spawn prop on surface: " + prop_id}
			var p_rec: Dictionary = p_inst.get_meta("record_ref")
			var p_uid: String = String((p_rec["data"] as Dictionary).get("inst_uid", ""))
			var wb_ps: SummerhouseWorkbench = _get_workbench()
			if wb_ps != null and bool(params.get("record_undo", true)):
				wb_ps._push_history({
					"op": "place",
					"inst_uid": p_uid,
					"bundle": {"entry": (p_rec["data"] as Dictionary).duplicate(true), "detached_links": []}
				})
			broadcast_event("asset_spawned", {"inst_uid": p_uid, "block_id": prop_id, "host_uid": host_uid, "plane_id": pl_d.get("id", "")})
			return {
				"ok": true,
				"inst_uid": p_uid,
				"host_uid": host_uid,
				"plane_index": chosen_idx,
				"plane_id": String(pl_d.get("id", "tier_%d" % chosen_idx)),
				"world_pos": prop_entry["pos"],
				"data": p_rec["data"]
			}

		"building.spawn":
			if scene_loader == null or scene_loader.is_indoor_scene:
				return {"ok": false, "msg": "Outdoor scene required for parametric building"}
			var wb_bs: SummerhouseWorkbench = _get_workbench()
			var before_b_sp: Array = scene_loader.outdoor_buildings.duplicate(true)
			var before_sel_sp: String = scene_loader.selected_bldg_id
			var new_bid: String = String(params.get("id", "bldg_agent_%d" % (scene_loader.outdoor_buildings.size() + 1)))
			var b_spec_new: Dictionary = {
				"id": new_bid,
				"pos": params.get("pos", [0.0, 0.0, 0.0]),
				"rot_y": float(params.get("rot_y", 0.0)),
				"width_m": clampf(float(params.get("width_m", 4.6)), 2.2, 16.0),
				"depth_m": clampf(float(params.get("depth_m", 3.6)), 2.2, 14.0),
				"floors": clampi(int(params.get("floors", 1)), 1, 2),
				"floor_height_m": clampf(float(params.get("floor_height_m", 3.25)), 2.4, 4.6),
				"plinth_height_m": clampf(float(params.get("plinth_height_m", 0.58)), 0.16, 1.4),
				"roof_type": String(params.get("roof_type", "gable")),
				"roof_height_m": clampf(float(params.get("roof_height_m", 1.88)), 0.45, 3.4),
				"theme": String(params.get("theme", "timber_cream")),
				"jetty_2f": bool(params.get("jetty_2f", true)),
				"wing_mode": String(params.get("wing_mode", "none")),
				"has_exterior_stair": bool(params.get("has_exterior_stair", false)),
				"recessed_porch": bool(params.get("recessed_porch", false))
			}
			var added_b: Dictionary = scene_loader.add_outdoor_building_from_spec(b_spec_new, true)
			if wb_bs != null and bool(params.get("record_undo", true)):
				wb_bs._push_history({
					"op": "arch_spec",
					"is_indoor": false,
					"before_bldgs": before_b_sp,
					"before_sel": before_sel_sp,
					"after_bldgs": scene_loader.outdoor_buildings.duplicate(true),
					"after_sel": scene_loader.selected_bldg_id
				})
			_ensure_nav_baked()
			broadcast_event("building_spawned", {"id": new_bid, "spec": added_b})
			return {"ok": true, "id": new_bid, "building": added_b}

		"building.update_spec":
			if scene_loader == null or scene_loader.is_indoor_scene:
				return {"ok": false, "msg": "Outdoor scene required for parametric building"}
			var target_bid: String = String(params.get("id", params.get("building_id", scene_loader.selected_bldg_id))).strip_edges()
			var patch_b: Dictionary = params.get("spec", params).duplicate(true) if params.get("spec", null) is Dictionary else params.duplicate(true)
			patch_b.erase("id")
			patch_b.erase("building_id")
			patch_b.erase("record_undo")
			var wb_bu: SummerhouseWorkbench = _get_workbench()
			var bu_res: Dictionary = {}
			if wb_bu != null:
				bu_res = wb_bu.patch_outdoor_building_spec_with_history(target_bid, patch_b, bool(params.get("record_undo", true)))
			else:
				for bi in range(scene_loader.outdoor_buildings.size()):
					if String(scene_loader.outdoor_buildings[bi].get("id", "")) == target_bid:
						var upd_d: Dictionary = scene_loader.outdoor_buildings[bi].duplicate(true)
						for bk in patch_b.keys():
							upd_d[String(bk)] = patch_b[bk]
						scene_loader.update_selected_outdoor_building(upd_d)
						bu_res = {"ok": true, "building": upd_d}
						break
			if bool(bu_res.get("ok", false)):
				_ensure_nav_baked()
				broadcast_event("building_updated", {"id": target_bid, "building": bu_res.get("building", {})})
			return bu_res

		"asset.mutate_ugc":
			if scene_loader == null or scene_loader.catalog == null:
				return {"_rpc_error": {"code": -32603, "message": "Scene loader not ready"}}
			var mu_uid: String = String(params.get("inst_uid", "")).strip_edges()
			var rec_mu: Dictionary = scene_loader.find_record_by_uid(mu_uid)
			if rec_mu.is_empty():
				return {"ok": false, "msg": "Asset uid not found: " + mu_uid}
			var d_mu: Dictionary = rec_mu.get("data", {})
			var bid_mu: String = String(d_mu.get("id", ""))
			if not scene_loader.catalog.is_ugc_procedural(bid_mu):
				return {"ok": false, "msg": "Asset is not procedural UGC: " + bid_mu}
			var req_seed: int = int(params.get("ugc_seed", -1))
			var patch_mu: Dictionary = (params.get("ugc_params", {}) as Dictionary).duplicate(true) if params.get("ugc_params", null) is Dictionary else {}
			if params.has("width_delta") and absf(float(params["width_delta"])) > 0.001:
				var bm_mu: Dictionary = scene_loader.catalog.get_block(bid_mu)
				var bp_mu: Dictionary = bm_mu.get("params", {}) if bm_mu.get("params", null) is Dictionary else {}
				var cur_pmu: Dictionary = (d_mu.get("ugc_params", {}) as Dictionary) if d_mu.get("ugc_params", null) is Dictionary else {}
				var cur_w_mu: float = float(cur_pmu.get("width_m", bp_mu.get("width_m", 2.0)))
				patch_mu["width_m"] = snappedf(cur_w_mu + float(params["width_delta"]), 0.05)
			var repl_flag: bool = bool(params.get("replace_params", false))
			var undo_flag: bool = bool(params.get("record_undo", true))
			var wb_mu: SummerhouseWorkbench = _get_workbench()
			var mu_out: Dictionary = {}
			if wb_mu != null:
				mu_out = wb_mu.execute_ugc_mutation_with_history(mu_uid, req_seed, patch_mu, repl_flag, undo_flag)
			else:
				var merged_p: Dictionary = {} if repl_flag else ((d_mu.get("ugc_params", {}) as Dictionary).duplicate(true) if d_mu.get("ugc_params", null) is Dictionary else {})
				for pk in patch_mu.keys():
					merged_p[String(pk)] = patch_mu[pk]
				mu_out = scene_loader.apply_ugc_state_to_uid(mu_uid, req_seed, merged_p, true)
			if bool(mu_out.get("ok", false)):
				_ensure_nav_baked()
				broadcast_event("asset_ugc_mutated", {
					"inst_uid": mu_uid,
					"block_id": bid_mu,
					"ugc_seed": mu_out.get("after_seed", req_seed),
					"ugc_params": mu_out.get("after_params", patch_mu),
					"socket_count": mu_out.get("socket_count", 0)
				})
			return mu_out

		"blueprint.list":
			if scene_loader == null or scene_loader.catalog == null:
				return {"_rpc_error": {"code": -32603, "message": "Catalog not ready"}}
			var cat_filter: String = String(params.get("category", "")).strip_edges()
			var arch_filter: String = String(params.get("archetype", "")).strip_edges()
			var only_decl: bool = bool(params.get("only_declarative", false))
			var bp_items: Array[Dictionary] = []
			var all_bids: Array = scene_loader.catalog.blocks.keys()
			all_bids.sort()
			for bid_v in all_bids:
				var bid_s: String = String(bid_v)
				if not scene_loader.catalog.is_ugc_procedural(bid_s):
					continue
				var bm: Dictionary = scene_loader.catalog.get_block(bid_s)
				var arch_s: String = String(bm.get("archetype", "ugc_primitive_assembly"))
				if not cat_filter.is_empty() and String(bm.get("category", "")) != cat_filter:
					continue
				if not arch_filter.is_empty() and arch_s != arch_filter:
					continue
				if only_decl and arch_s != "ugc_primitive_assembly":
					continue
				var sz_v: Vector3 = scene_loader.catalog.get_block_size_vec(bid_s)
				bp_items.append({
					"id": bid_s,
					"label": String(bm.get("label", bid_s)),
					"category": String(bm.get("category", "ugc_procedural")),
					"archetype": arch_s,
					"mount": String(bm.get("mount", "ground")),
					"wall_only": scene_loader.catalog.is_wall_mounted(bid_s),
					"rotatable": scene_loader.catalog.is_rotatable_block(bid_s),
					"is_surface_host": bool(bm.get("is_surface_host", false)),
					"default_seed": int(bm.get("default_seed", 101)),
					"size_m": [snappedf(sz_v.x, 0.01), snappedf(sz_v.y, 0.01), snappedf(sz_v.z, 0.01)],
					"editable_params": UgcProceduralAssetBuilder.extract_editable_param_specs(bm),
					"used_ramps": bm.get("used_ramps", []),
					"socket_count": (bm.get("sockets", []) as Array).size()
				})
			return {"ok": true, "count": bp_items.size(), "blueprints": bp_items}

		"blueprint.get":
			if scene_loader == null or scene_loader.catalog == null:
				return {"_rpc_error": {"code": -32603, "message": "Catalog not ready"}}
			var g_id: String = String(params.get("block_id", params.get("id", ""))).strip_edges()
			if not scene_loader.catalog.is_ugc_procedural(g_id):
				return {"ok": false, "msg": "Procedural blueprint not found: " + g_id}
			var bm_g: Dictionary = scene_loader.catalog.get_block(g_id).duplicate(true)
			var lint_g: Dictionary = UgcProceduralAssetBuilder.lint_blueprint(scene_loader.catalog, bm_g)
			return {
				"ok": true,
				"block_id": g_id,
				"blueprint": bm_g,
				"editable_params": UgcProceduralAssetBuilder.extract_editable_param_specs(bm_g),
				"lint": lint_g
			}

		"blueprint.lint":
			if scene_loader == null or scene_loader.catalog == null:
				return {"_rpc_error": {"code": -32603, "message": "Catalog not ready"}}
			var cand_bp: Dictionary = params.get("blueprint", params) if params.get("blueprint", null) is Dictionary else params
			var seed_l: int = int(params.get("ugc_seed", -1))
			var ov_l: Dictionary = params.get("ugc_params", {}) if params.get("ugc_params", null) is Dictionary else {}
			return UgcProceduralAssetBuilder.lint_blueprint(scene_loader.catalog, cand_bp, seed_l, ov_l)

		"blueprint.register":
			if scene_loader == null or scene_loader.catalog == null:
				return {"_rpc_error": {"code": -32603, "message": "Catalog not ready"}}
			if not (params.get("blueprint", null) is Dictionary):
				return {"ok": false, "msg": "Missing 'blueprint' dictionary"}
			var raw_bp: Dictionary = (params["blueprint"] as Dictionary).duplicate(true)
			var req_bid: String = String(raw_bp.get("id", "")).strip_edges()
			if req_bid.is_empty():
				return {"ok": false, "msg": "Blueprint 'id' must not be empty"}
			if scene_loader.catalog.has_block(req_bid) and not scene_loader.catalog.is_ugc_procedural(req_bid):
				return {"ok": false, "msg": "Cannot overwrite static non-UGC block id: " + req_bid}

			if bool(params.get("enforce_pixel_guard", false)):
				raw_bp["pixel_guard"] = true
			var clean_bp: Dictionary = ValleyHomePackage._sanitize_blueprint_dict(raw_bp, scene_loader.catalog)
			var lint_r: Dictionary = UgcProceduralAssetBuilder.lint_blueprint(scene_loader.catalog, clean_bp)
			if not bool(lint_r.get("ok", false)):
				return {"ok": false, "msg": "Blueprint lint failed", "lint": lint_r}

			var persist_u: bool = bool(params.get("persist", false))
			var reg_id: String = scene_loader.catalog.register_ugc_blueprint(clean_bp, persist_u)
			if not reg_id.is_empty() and not scene_loader.current_scene_path.begins_with("guest://"):
				main_ctrl.world_session.blueprints[reg_id] = clean_bp.duplicate(true)
			var reg_meta: Dictionary = scene_loader.catalog.get_block(reg_id)

			var prev_d: Dictionary = UgcProceduralAssetBuilder.rasterize_32x32_preview(scene_loader.catalog, reg_meta)
			var wb_reg: SummerhouseWorkbench = _get_workbench()
			if wb_reg != null:
				if wb_reg.thumb_baker != null:
					var icon_img: Image = prev_d.get("image", null)
					if icon_img != null:
						wb_reg.thumb_baker.icon_textures[reg_id] = ImageTexture.create_from_image(icon_img)
					wb_reg.thumb_baker.queue_bake_items([reg_id])
				wb_reg._rebuild_drawer_items()

			var reloaded_cnt: int = 0
			if bool(params.get("hot_reload_placed", true)):
				reloaded_cnt = scene_loader.hot_reload_placed_blueprint_instances(reg_id, false)
				if reloaded_cnt > 0:
					_ensure_nav_baked()

			var out_reg: Dictionary = {
				"ok": true,
				"block_id": reg_id,
				"persisted": persist_u,
				"hot_reloaded_instances": reloaded_cnt,
				"aabb": reg_meta.get("aabb", {}),
				"sockets": reg_meta.get("sockets", []),
				"lights": reg_meta.get("lights", []),
				"editable_params": UgcProceduralAssetBuilder.extract_editable_param_specs(reg_meta),
				"lint": lint_r
			}
			if bool(params.get("include_preview", true)):
				out_reg["preview"] = {
					"png_base64": prev_d["png_base64"],
					"tile_px": prev_d["tile_px"],
					"solid_px": prev_d["solid_px"],
					"pure_black_px": prev_d["pure_black_px"],
					"triangle_count": prev_d["triangle_count"],
					"ascii_16x16": prev_d["ascii_16x16"]
				}
			broadcast_event("blueprint_registered", {
				"block_id": reg_id,
				"hot_reloaded_instances": reloaded_cnt,
				"triangle_count": prev_d["triangle_count"]
			})
			return out_reg

		"blueprint.preview_thumbnail":
			if scene_loader == null or scene_loader.catalog == null:
				return {"_rpc_error": {"code": -32603, "message": "Catalog not ready"}}
			var target_bp: Dictionary = {}
			var prev_id: String = String(params.get("block_id", params.get("id", ""))).strip_edges()
			if params.get("blueprint", null) is Dictionary:
				target_bp = ValleyHomePackage._sanitize_blueprint_dict(params["blueprint"] as Dictionary, scene_loader.catalog)
				prev_id = String(target_bp.get("id", "inline_preview"))
			elif scene_loader.catalog.is_ugc_procedural(prev_id):
				target_bp = scene_loader.catalog.get_block(prev_id)
			else:
				return {"ok": false, "msg": "Provide procedural 'block_id' or inline 'blueprint' dict"}
			var p_seed: int = int(params.get("ugc_seed", -1))
			var p_ov: Dictionary = params.get("ugc_params", {}) if params.get("ugc_params", null) is Dictionary else {}
			var p_var: String = String(params.get("variant", "default"))
			var p_rm_raw: Dictionary = params.get("custom_remap", {}) if params.get("custom_remap", null) is Dictionary else {}
			var eff_rm_p: Dictionary = scene_loader.catalog.resolve_effective_remap(prev_id, p_var, p_rm_raw) if scene_loader.catalog.has_block(prev_id) else p_rm_raw
			var p_yaw: float = float(params.get("yaw_deg", 0.0))
			var pv_res: Dictionary = UgcProceduralAssetBuilder.rasterize_32x32_preview(
				scene_loader.catalog, target_bp, p_seed, p_ov, eff_rm_p, p_yaw
			)
			return {
				"ok": true,
				"block_id": prev_id,
				"png_base64": pv_res["png_base64"],
				"tile_px": pv_res["tile_px"],
				"solid_px": pv_res["solid_px"],
				"pure_black_px": pv_res["pure_black_px"],
				"triangle_count": pv_res["triangle_count"],
				"aabb": pv_res["aabb"],
				"ascii_16x16": pv_res["ascii_16x16"]
			}

		"editor.undo":
			var wb_u: SummerhouseWorkbench = _get_workbench()
			if wb_u == null:
				return {"ok": false, "msg": "Workbench not ready"}
			var u_res: Dictionary = wb_u.perform_undo()
			broadcast_event("editor_history_changed", {"action": "undo", "result": u_res})
			return u_res

		"editor.redo":
			var wb_r: SummerhouseWorkbench = _get_workbench()
			if wb_r == null:
				return {"ok": false, "msg": "Workbench not ready"}
			var r_res: Dictionary = wb_r.perform_redo()
			broadcast_event("editor_history_changed", {"action": "redo", "result": r_res})
			return r_res

		"editor.set_xray":
			var wb_x: SummerhouseWorkbench = _get_workbench()
			if wb_x == null:
				return {"ok": false, "msg": "Workbench not ready"}
			if params.has("open_workbench"):
				wb_x.set_workbench_open(bool(params["open_workbench"]))
			var x_res: Dictionary = wb_x.set_xray_mode(
				String(params.get("mode", "auto")),
				params.get("focus_world", null),
				float(params.get("radius_m", -1.0))
			)
			broadcast_event("editor_xray_changed", x_res)
			return x_res

		"editor.inspect_target":
			var wb_i: SummerhouseWorkbench = _get_workbench()
			if wb_i == null:
				return {"ok": false, "msg": "Workbench not ready"}
			if bool(params.get("open_workbench", true)) and not wb_i.is_open:
				wb_i.set_workbench_open(true)
			var i_res: Dictionary = wb_i.select_inspected_target(
				String(params.get("kind", "asset")),
				String(params.get("target_id", ""))
			)
			broadcast_event("editor_inspector_changed", i_res)
			return i_res

		"editor.get_thumbnails_stats":
			var wb_t: SummerhouseWorkbench = _get_workbench()
			if wb_t == null:
				return {"ok": false, "msg": "Workbench not ready"}
			return wb_t.get_thumbnails_stats()

		"resident.move_to":
			var cid_m: String = String(params.get("char_id", ""))
			var act_m: ValleyResidentActor = _find_resident(cid_m)
			if act_m == null:
				return {"ok": false, "msg": "Resident not found: " + cid_m}
			_notify_autonomy_override(act_m, float(params.get("override_hold_s", 18.0)))
			_stand_up_actor_if_needed(act_m)
			var tp: Vector3 = _arr_to_vec3(params.get("target_pos", [0, 0, 0]), act_m.position)
			var spd: float = float(params.get("speed_m_s", 4.6))
			var inst_flag: bool = bool(params.get("instant", false))
			act_m.walk_to_world_pos(tp, spd, inst_flag)
			return {
				"ok": true,
				"char_id": act_m.char_id,
				"from_pos": [snappedf(act_m.position.x, 0.01), snappedf(act_m.position.y, 0.01), snappedf(act_m.position.z, 0.01)],
				"target_pos": [snappedf(tp.x, 0.01), snappedf(tp.y, 0.01), snappedf(tp.z, 0.01)]
			}

		"resident.navigate_to":
			_ensure_nav_baked()
			var cid_n: String = String(params.get("char_id", ""))
			var act_n: ValleyResidentActor = _find_resident(cid_n)
			if act_n == null or nav_graph == null:
				return {"ok": false, "msg": "Resident or NavGraph not ready: " + cid_n}
			_notify_autonomy_override(act_n, float(params.get("override_hold_s", 18.0)))
			_stand_up_actor_if_needed(act_n)

			var pre_prop: String = String(params.get("pre_equip_prop", ""))
			if not pre_prop.is_empty():
				act_n.equip_handheld_prop(scene_loader.catalog, pre_prop)
			var pre_emote: String = String(params.get("departure_emote", ""))
			var pre_text: String = String(params.get("departure_text", ""))
			if not pre_emote.is_empty() or not pre_text.is_empty():
				act_n.show_pixel_bubble(pre_emote, pre_text, float(params.get("bubble_duration_s", 6.0)), String(params.get("bubble_style", "")))

			var target_sc: String = String(params.get("target_scene", ""))
			var spd_n: float = float(params.get("speed_m_s", 5.4))
			var inst_n: bool = bool(params.get("instant", false))

			if not target_sc.is_empty() and target_sc != scene_loader.current_scene_path:
				var p_info: Dictionary = nav_graph.find_portal_leading_to_target(scene_loader, act_n.position, target_sc, "")
				if p_info.is_empty():
					return {"ok": false, "msg": "No portal in current scene leads to: " + target_sc}
				var leg1: Dictionary = nav_graph.find_path_world(world_3d, act_n.position, p_info["approach_pos"], true)
				if not bool(leg1.get("ok", false)) or leg1.get("partial", false):
					return {"ok": false, "msg": "Cannot find path to portal: " + String(p_info.get("portal_uid", ""))}
				var wps1: Array[Vector3] = []
				for wv1 in leg1["waypoints"]:
					wps1.append(wv1 as Vector3)
				act_n.follow_nav_waypoints(wps1, spd_n, inst_n, {
					"kind": "cross_portal",
					"owner": "daemon",
					"portal_uid": String(p_info.get("portal_uid", "")),
					"portal_to": String(p_info["portal_to"]),
					"continuation": {"method": "resident.navigate_to", "params": params}
				})
				return {
					"ok": true,
					"cross_scene": true,
					"char_id": act_n.char_id,
					"via_portal": String(p_info.get("portal_uid", "")),
					"portal_to": String(p_info["portal_to"]),
					"leg1_waypoints": _vec3_arr_to_json(wps1)
				}

			var goal_p: Vector3 = _arr_to_vec3(params.get("target_pos", [0, 0, 0]), act_n.position)
			var nav_res: Dictionary = nav_graph.find_path_world(world_3d, act_n.position, goal_p, bool(params.get("smooth", true)))
			if not bool(nav_res.get("ok", false)):
				return {"ok": false, "reason": String(nav_res.get("reason", "path_failed"))}
			if nav_res.get("partial", false):
				return {"ok": false, "reason": "path_blocked_partial", "partial": true}
			if absf(nav_res.waypoints.back().y - goal_p.y) > ValleyResidentActor.ARRIVAL_HEIGHT_M:
				return {"ok": false, "reason": "wrong_level"}
			var wps_n: Array[Vector3] = []
			for wvn in nav_res["waypoints"]:
				wps_n.append(wvn as Vector3)
			var meta_n: Dictionary = {
				"kind": "navigate_to",
				"equip_prop": String(params.get("equip_prop", "")),
				"arrival_emote": String(params.get("arrival_emote", "")),
				"arrival_text": String(params.get("arrival_text", "")),
				"bubble_duration_s": float(params.get("bubble_duration_s", 8.0)),
				"bubble_style": String(params.get("bubble_style", ""))
			}
			act_n.follow_nav_waypoints(wps_n, spd_n, inst_n, meta_n)
			return {
				"ok": true,
				"cross_scene": false,
				"char_id": act_n.char_id,
				"length_m": nav_res["length_m"],
				"grid_steps": nav_res["grid_steps"],
				"waypoints": _vec3_arr_to_json(wps_n)
			}

		"resident.navigate_and_interact":
			_ensure_nav_baked()
			var cid_i: String = String(params.get("char_id", ""))
			var act_i: ValleyResidentActor = _find_resident(cid_i)
			if act_i == null or nav_graph == null:
				return {"ok": false, "msg": "Resident or NavGraph not ready: " + cid_i}
			_notify_autonomy_override(act_i, float(params.get("override_hold_s", 18.0)))
			_stand_up_actor_if_needed(act_i)

			var pre_prop2: String = String(params.get("pre_equip_prop", ""))
			if not pre_prop2.is_empty():
				act_i.equip_handheld_prop(scene_loader.catalog, pre_prop2)
			var pre_emote2: String = String(params.get("departure_emote", ""))
			var pre_text2: String = String(params.get("departure_text", ""))
			if not pre_emote2.is_empty() or not pre_text2.is_empty():
				act_i.show_pixel_bubble(pre_emote2, pre_text2, float(params.get("bubble_duration_s", 6.0)), String(params.get("bubble_style", "")))

			var target_uid_i: String = String(params.get("target_uid", ""))
			var target_sc_i: String = String(params.get("target_scene", ""))
			var spd_i: float = float(params.get("speed_m_s", 5.6))
			var inst_i: bool = bool(params.get("instant", false))

			var rec_local: Dictionary = scene_loader.find_record_by_uid(target_uid_i) if (target_sc_i.is_empty() or target_sc_i == scene_loader.current_scene_path) else {}

			if rec_local.is_empty():
				var portal_d: Dictionary = nav_graph.find_portal_leading_to_target(scene_loader, act_i.position, target_sc_i, target_uid_i, Callable(main_ctrl, "prepare_destination"))
				if portal_d.is_empty():
					return {"ok": false, "msg": "Target uid '%s' not found locally or behind any linked portal" % target_uid_i}
				var leg1_p: Dictionary = nav_graph.find_path_world(world_3d, act_i.position, portal_d["approach_pos"], true)
				if not bool(leg1_p.get("ok", false)) or leg1_p.get("partial", false):
					return {"ok": false, "msg": "Path to portal '%s' blocked" % String(portal_d.get("portal_uid", ""))}
				var wps_p: Array[Vector3] = []
				for wvp in leg1_p["waypoints"]:
					wps_p.append(wvp as Vector3)
				act_i.follow_nav_waypoints(wps_p, spd_i, inst_i, {
					"kind": "cross_portal",
					"owner": "daemon",
					"portal_uid": String(portal_d.get("portal_uid", "")),
					"portal_to": String(portal_d["portal_to"]),
					"continuation": {"method": "resident.navigate_and_interact", "params": params}
				})
				return {
					"ok": true,
					"cross_scene": true,
					"char_id": act_i.char_id,
					"target_uid": target_uid_i,
					"via_portal": String(portal_d.get("portal_uid", "")),
					"portal_to": String(portal_d["portal_to"]),
					"leg1_length_m": leg1_p["length_m"],
					"leg1_waypoints": _vec3_arr_to_json(wps_p)
				}

			var ap_info: Dictionary = nav_graph.compute_asset_approach_point(scene_loader, rec_local, act_i.position, act_i)
			if not bool(ap_info.get("ok", false)):
				return {"ok": false, "msg": "No walkable approach point around: " + target_uid_i}

			var req_act: String = String(params.get("action", "auto"))
			if req_act in ["sit", "auto", ""] and not ap_info.get("is_seat", false):
				var sockets: Array = rec_local.get("dynamic_sockets", scene_loader.catalog.get_block(ap_info.block_id).get("sockets", []))
				for socket in sockets:
					if socket is Dictionary and socket.get("type", "") == "seat":
						return {"ok": false, "reason": "seat_unavailable", "target_uid": target_uid_i}
				if req_act == "sit":
					return {"ok": false, "reason": "not_a_seat", "target_uid": target_uid_i}
			if bool(ap_info.get("is_portal", false)) and (req_act == "auto" or req_act == "enter_portal") and not String(ap_info.get("portal_to", "")).is_empty():
				if not capability_bus.can_use_portal(scene_loader, target_uid_i, ap_info.portal_to):
					return {"ok": false, "reason": "portal_unavailable"}
				var leg_door: Dictionary = nav_graph.find_path_world(world_3d, act_i.position, ap_info["approach_pos"], true)
				if not bool(leg_door.get("ok", false)) or leg_door.get("partial", false):
					return {"ok": false, "msg": "Cannot navigate to door: " + target_uid_i}
				var wps_d: Array[Vector3] = []
				for wvd in leg_door["waypoints"]:
					wps_d.append(wvd as Vector3)
				act_i.follow_nav_waypoints(wps_d, spd_i, inst_i, {
					"kind": "cross_portal",
					"owner": "daemon",
					"portal_uid": target_uid_i,
					"portal_to": String(ap_info["portal_to"]),
					"continuation": {}
				})
				return {
					"ok": true,
					"cross_scene": true,
					"char_id": act_i.char_id,
					"via_portal": target_uid_i,
					"portal_to": String(ap_info["portal_to"]),
					"leg1_waypoints": _vec3_arr_to_json(wps_d)
				}

			var path_i: Dictionary = nav_graph.find_path_world(world_3d, act_i.position, ap_info["approach_pos"], true)
			if not bool(path_i.get("ok", false)) or bool(path_i.get("partial", false)):
				return {
					"ok": false,
					"reason": "path_blocked_partial" if bool(path_i.get("partial", false)) else String(path_i.get("reason", "path_failed")),
					"partial": bool(path_i.get("partial", false)),
					"target_uid": target_uid_i
				}
			var wps_i: Array[Vector3] = []
			for wvi in path_i["waypoints"]:
				wps_i.append(wvi as Vector3)
			var meta_i: Dictionary = {
				"kind": "navigate_and_interact",
				"approach_pos": ap_info["approach_pos"],
				"target_transform": rec_local.node.global_transform,
				"target_iid": rec_local.node.get_instance_id(),
				"target_uid": target_uid_i,
				"action": req_act,
				"action_args": params.get("args", {}),
				"seat_info": ap_info.get("seat_info", {}),
				"instant_interact": bool(params.get("instant_interact", false)),
				"equip_prop": String(params.get("equip_prop", "")),
				"arrival_emote": String(params.get("arrival_emote", "")),
				"arrival_text": String(params.get("arrival_text", "")),
				"bubble_duration_s": float(params.get("bubble_duration_s", 8.0)),
				"bubble_style": String(params.get("bubble_style", ""))
			}
			if req_act in ["sit", "auto", ""] and ap_info.get("is_seat", false):
				if absf(ap_info.approach_pos.y - ap_info.seat_info.stand_front_pos.y) > 0.52:
					return {"ok": false, "reason": "wrong_level", "target_uid": target_uid_i}
				meta_i["reserved_socket"] = ap_info.seat_info.socket_uid
			act_i.follow_nav_waypoints(wps_i, spd_i, inst_i, meta_i)
			return {
				"ok": true,
				"cross_scene": false,
				"char_id": act_i.char_id,
				"target_uid": target_uid_i,
				"is_seat": bool(ap_info.get("is_seat", false)),
				"length_m": path_i["length_m"],
				"waypoints": _vec3_arr_to_json(wps_i)
			}

		"resident.emote":
			var act_em: ValleyResidentActor = _find_resident(String(params.get("char_id", "")))
			if act_em == null:
				return {"ok": false, "msg": "Resident not found"}
			_notify_autonomy_override(act_em, float(params.get("override_hold_s", 18.0)))
			if bool(params.get("clear", false)):
				act_em.clear_pixel_bubble()
				return {"ok": true, "char_id": act_em.char_id, "cleared": true}
			var b_info: Dictionary = act_em.show_pixel_bubble(
				String(params.get("emote", "")),
				String(params.get("text", "")),
				float(params.get("duration_s", 7.5)),
				String(params.get("style", ""))
			)
			if bool(params.get("hop", false)):
				act_em.trigger_greet_hop()
			return {"ok": true, "char_id": act_em.char_id, "bubble": b_info}

		"resident.equip_prop":
			var act_eq: ValleyResidentActor = _find_resident(String(params.get("char_id", "")))
			if act_eq == null or scene_loader == null:
				return {"ok": false, "msg": "Resident not found"}
			_notify_autonomy_override(act_eq, float(params.get("override_hold_s", 18.0)))
			return act_eq.equip_handheld_prop(
				scene_loader.catalog,
				String(params.get("prop_id", "")),
				int(params.get("hand_side", 0))
			)

		"resident.unequip_prop":
			var act_uq: ValleyResidentActor = _find_resident(String(params.get("char_id", "")))
			if act_uq == null:
				return {"ok": false, "msg": "Resident not found"}
			_notify_autonomy_override(act_uq, float(params.get("override_hold_s", 18.0)))
			act_uq.unequip_handheld_prop()
			return {"ok": true, "char_id": act_uq.char_id, "equipped_prop": ""}

		"resident.sit":
			var act_st: ValleyResidentActor = _find_resident(String(params.get("char_id", "")))
			if act_st == null:
				return {"ok": false, "msg": "Resident not found"}
			_notify_autonomy_override(act_st, float(params.get("override_hold_s", 18.0)))
			if not act_st.is_seated_or_seating():
				var msg_s: String = scene_loader.interact_with_resident(act_st, bool(params.get("instant", false)))
				return {"ok": act_st.is_seated_or_seating(), "msg": msg_s}
			return {"ok": true, "msg": "Already seated"}

		"resident.stand":
			var act_up: ValleyResidentActor = _find_resident(String(params.get("char_id", "")))
			if act_up == null:
				return {"ok": false, "msg": "Resident not found"}
			_notify_autonomy_override(act_up, float(params.get("override_hold_s", 18.0)))
			if act_up.is_seated_or_seating():
				var msg_u: String = scene_loader.interact_with_resident(act_up, bool(params.get("instant", false)))
				return {"ok": true, "msg": msg_u}
			return {"ok": true, "msg": "Already standing"}

		"resident.hop":
			var act_hp: ValleyResidentActor = _find_resident(String(params.get("char_id", "")))
			if act_hp == null:
				return {"ok": false, "msg": "Resident not found"}
			_notify_autonomy_override(act_hp, float(params.get("override_hold_s", 18.0)))
			act_hp.trigger_greet_hop()
			return {"ok": true, "char_id": act_hp.char_id}

		"resident.list_catalog":
			if scene_loader == null:
				return {"_rpc_error": {"code": -32603, "message": "Scene loader not ready"}}
			var reg_lc: ValleyCharacterRegistry = scene_loader.character_registry if scene_loader.character_registry != null else ValleyCharacterRegistry.get_shared(scene_loader.catalog)
			if bool(params.get("rescan_user_dir", false)):
				reg_lc.scan_user_characters_dir()
			var list_c: Array[Dictionary] = reg_lc.list_catalog_summaries()
			var active_ids: Array[String] = []
			for act_i in scene_loader.resident_actors:
				if is_instance_valid(act_i):
					active_ids.append(act_i.char_id)
			return {
				"ok": true,
				"schema": ValleyCharacterValidator.SCHEMA_ID,
				"strict_height_px": ValleyCharacterValidator.STRICT_HEIGHT_PX,
				"count": list_c.size(),
				"characters": list_c,
				"active_scene_residents": active_ids
			}

		"resident.validate_pack":
			var cat_vp: ValleyCatalog = scene_loader.catalog if scene_loader != null else null
			var strict_blk: bool = bool(params.get("strict_pure_black", true))
			if params.has("dir_path"):
				var dp_v: String = String(params["dir_path"]).strip_edges()
				if not ValleyCharacterValidator.is_safe_character_dir_path(dp_v):
					return {"ok": false, "reason": "unsafe_dir_path", "errors": ["dir_path must stay inside user://characters/ or res://assets/characters/ without '..'"], "checks": {}}
				var sp_v: Dictionary = ValleyCharacterRegistry._read_dir_spec_or_infer(dp_v, dp_v.get_file())
				if params.get("spec", null) is Dictionary:
					var ov: Dictionary = params["spec"]
					for ok_k in ov.keys():
						sp_v[ok_k] = ov[ok_k]
				var imgs_v: Dictionary = ValleyCharacterRegistry.collect_images_from_directory(sp_v, dp_v)
				return ValleyCharacterValidator.validate_pack_images(sp_v, imgs_v, cat_vp, strict_blk)
			elif params.get("textures_b64", null) is Dictionary:
				var sp_b: Dictionary = (params.get("spec", {}) as Dictionary) if params.get("spec", null) is Dictionary else {}
				var dec_v: Dictionary = ValleyCharacterRegistry.decode_images_from_b64_dict(params["textures_b64"])
				var dec_errs: Array = dec_v.get("decode_errors", [])
				if not dec_errs.is_empty():
					return {"ok": false, "errors": dec_errs, "checks": {}}
				return ValleyCharacterValidator.validate_pack_images(sp_b, dec_v["images"], cat_vp, strict_blk)
			return {"ok": false, "errors": ["Provide either 'dir_path' or 'textures_b64'"], "checks": {}}

		"resident.register_custom":
			if scene_loader == null:
				return {"_rpc_error": {"code": -32603, "message": "Scene loader not ready"}}
			var reg_rc: ValleyCharacterRegistry = scene_loader.character_registry if scene_loader.character_registry != null else ValleyCharacterRegistry.get_shared(scene_loader.catalog)
			var persist_u: bool = bool(params.get("persist", false))
			var sanitize_blk: bool = bool(params.get("auto_sanitize_black", true))
			var reg_out: Dictionary = {}
			if params.has("dir_path"):
				reg_out = reg_rc.register_custom_from_directory(String(params["dir_path"]).strip_edges(), persist_u, false, sanitize_blk)
			elif params.get("textures_b64", null) is Dictionary:
				var sp_rc: Dictionary = (params.get("spec", {}) as Dictionary).duplicate(true) if params.get("spec", null) is Dictionary else {}
				if params.has("char_id") and not sp_rc.has("id"):
					sp_rc["id"] = String(params["char_id"])
				reg_out = reg_rc.register_custom_from_b64_payload(sp_rc, params["textures_b64"], persist_u, false, sanitize_blk)
			else:
				return {"ok": false, "errors": ["Provide either 'dir_path' or ('spec' + 'textures_b64')"]}
			if bool(reg_out.get("ok", false)):
				# 若当前场景已有同 ID 居民，实时热刷新其贴图与挂点，并同步写入 world_session.character_packs 以支持存档持久化!
				var r_cid: String = String(reg_out["char_id"])
				var rec_live: Dictionary = reg_rc.get_character_record(r_cid, false)
				for act_live in scene_loader.resident_actors:
					if is_instance_valid(act_live) and act_live.char_id == r_cid:
						act_live.apply_character_record(rec_live, true)
				if main_ctrl != null and main_ctrl.get("world_session") != null and not scene_loader.current_scene_path.begins_with("guest://"):
					var exported_pack: Dictionary = reg_rc.export_character_for_bundle(r_cid)
					if not exported_pack.is_empty():
						main_ctrl.world_session.character_packs[r_cid] = exported_pack
			return reg_out

		"resident.spawn":
			if scene_loader == null or main_ctrl == null:
				return {"_rpc_error": {"code": -32603, "message": "Scene loader not ready"}}
			var want_cid: String = String(params.get("char_id", "")).strip_edges()
			var raw_pos_v: Variant = params.get("pos", [0.0, 0.0, 1.5])
			if not (raw_pos_v is Array and (raw_pos_v as Array).size() >= 3):
				return {"ok": false, "reason": "invalid_position", "msg": "pos must be an array of 3 numbers"}
			var rp_a: Array = raw_pos_v
			if not ((rp_a[0] is float or rp_a[0] is int) and (rp_a[1] is float or rp_a[1] is int) and (rp_a[2] is float or rp_a[2] is int)):
				return {"ok": false, "reason": "invalid_position", "msg": "pos elements must be numeric"}
			var pos_sp := Vector3(float(rp_a[0]), float(rp_a[1]), float(rp_a[2]))
			var rep_cid: String = String(params.get("replace_char_id", "")).strip_edges()
			var seat_u: String = String(params.get("seat_uid", "")).strip_edges()
			var c_pitch: float = float(main_ctrl.get("cam_pitch_deg"))
			var c_yaw: float = float(main_ctrl.get("cam_yaw_deg"))
			var sp_res: Dictionary = scene_loader.spawn_or_replace_resident(want_cid, pos_sp, c_pitch, c_yaw, rep_cid, seat_u)
			if bool(sp_res.get("ok", false)):
				_rebind_resident_signals()
				if autonomy_director != null:
					autonomy_director._rebind_actors()
			return sp_res

		"vfx.spawn_transient":
			var vk: String = String(params.get("kind", "smoke_screen"))
			var vp: Vector3 = _arr_to_vec3(params.get("pos", [0, 0, 0]))
			var vr: float = float(params.get("radius_m", 2.5))
			var vd: float = float(params.get("duration_s", 10.0))
			var vid: String = String(params.get("id", ""))
			return capability_bus.spawn_transient_vfx(vk, vp, vr, vd, vid)

		"scene.switch":
			if main_ctrl == null:
				return {"ok": false}
			var loaded: bool = false
			if params.get("scene_path") is String:
				loaded = main_ctrl.call("load_scene_by_path", params.scene_path)
			elif not params.has("scene_path"):
				var index = params.get("scene_idx")
				if (index is int or index is float) and int(index) == index:
					loaded = main_ctrl.call("load_standalone_scene", int(index))
			if not loaded:
				return {"ok": false, "reason": "scene_load_failed", "scene_path": scene_loader.current_scene_path}
			_rebind_resident_signals()
			broadcast_event("scene_switched", {"scene_path": scene_loader.current_scene_path})
			return {"ok": true, "scene_path": scene_loader.current_scene_path}

		"scene.set_solar_hour":
			if main_ctrl == null or not main_ctrl.has_method("set_solar_hour"):
				return {"ok": false}
			var h_val: float = float(params.get("hour", 10.5))
			var s_info: Dictionary = main_ctrl.call("set_solar_hour", h_val)
			broadcast_event("solar_hour_changed", s_info)
			return s_info

		"scene.set_environment":
			var finish_result := {}
			if params.has("room_finishes"):
				if not params.room_finishes is Dictionary:
					return {"ok": false, "reason": "invalid_room_finishes"}
				var wb_room := _get_workbench()
				if wb_room == null:
					return {"ok": false, "reason": "workbench_unavailable"}
				finish_result = wb_room.apply_room_finishes(params.room_finishes)
				if not finish_result.ok:
					return finish_result
			if params.has("biome") and not scene_loader.is_indoor_scene:
				scene_loader.outdoor_biome = String(params["biome"])
				main_ctrl.call("_refresh_outdoor_flora")
			if params.has("weather") and not scene_loader.is_indoor_scene:
				scene_loader.scene_weather = String(params["weather"])
				if main_ctrl.get("nature") != null:
					main_ctrl.nature.pin_weather(true)
				main_ctrl.call("_sync_weather_and_lighting")
				if main_ctrl.get("nature") != null:
					main_ctrl.nature.advance(0.0)
			if params.has("solar_hour") and main_ctrl.has_method("set_solar_hour"):
				main_ctrl.call("set_solar_hour", float(params["solar_hour"]))
			elif params.has("time_preset"):
				main_ctrl.call("_apply_time_of_day", int(params["time_preset"]))
			if main_ctrl != null and main_ctrl.get("nature") != null and (params.has("auto_weather") or params.has("preview_shower") or params.has("ambience_muted")):
				var n_sub := {}
				if params.has("auto_weather"):
					n_sub["automatic"] = bool(params["auto_weather"])
				if params.has("preview_shower"):
					n_sub["preview_shower"] = bool(params["preview_shower"])
				if params.has("ambience_muted"):
					n_sub["ambience_muted"] = bool(params["ambience_muted"])
				main_ctrl.nature.apply_rpc_mode(n_sub)
			var environment := {
				"biome": scene_loader.outdoor_biome,
				"weather": scene_loader.scene_weather,
				"solar_hour": float(main_ctrl.get("solar_hour"))
			}
			if finish_result.has("finishes"):
				environment["room_finishes"] = finish_result.finishes
			broadcast_event("environment_changed", environment.merged({"time_preset": scene_loader.last_time_preset}))
			return environment.merged({"ok": true})

		"room.paint_floor_zone":
			var wb_fz: SummerhouseWorkbench = _get_workbench()
			if wb_fz == null:
				return {"ok": false, "msg": "Workbench not ready"}
			return wb_fz.paint_indoor_floor_zone(
				float(params.get("min_x", -2.0)),
				float(params.get("max_x", 2.0)),
				float(params.get("min_z", -2.0)),
				float(params.get("max_z", 2.0)),
				String(params.get("theme", "terracotta_bakery")),
				bool(params.get("record_undo", true))
			)

		"room.paint_wall_zone":
			var wb_wz: SummerhouseWorkbench = _get_workbench()
			if wb_wz == null:
				return {"ok": false, "msg": "Workbench not ready"}
			return wb_wz.paint_indoor_wall_zone(
				String(params.get("zone_key", "back_right")),
				String(params.get("theme", "terracotta_bakery")),
				bool(params.get("record_undo", true))
			)

		"room.clear_zones":
			var wb_cz: SummerhouseWorkbench = _get_workbench()
			if wb_cz == null:
				return {"ok": false, "msg": "Workbench not ready"}
			return wb_cz.clear_indoor_zones(bool(params.get("record_undo", true)))

		"room.mount_window":
			var wb_mw: SummerhouseWorkbench = _get_workbench()
			if wb_mw == null:
				return {"ok": false, "msg": "Workbench not ready"}
			return wb_mw.mount_dynamic_indoor_window(
				String(params.get("wall_face", "back")),
				float(params.get("offset", 0.0)),
				float(params.get("height_y", 2.85)),
				String(params.get("window_id", "ugc_indoor_daylight_window")),
				float(params.get("width_m", 2.20)),
				String(params.get("variant", "default")),
				bool(params.get("record_undo", true))
			)

		"autonomy.get_status":
			if autonomy_director == null:
				return {"ok": false, "msg": "Autonomy director not initialized"}
			return autonomy_director.get_status_snapshot()

		"autonomy.set_enabled":
			if autonomy_director == null:
				return {"ok": false, "msg": "Autonomy director not initialized"}
			return autonomy_director.set_enabled(bool(params.get("enabled", true)))

		"autonomy.list_affordances":
			if autonomy_director == null:
				return {"ok": false, "msg": "Autonomy director not initialized"}
			var raw_affs: Array[Dictionary] = autonomy_director.discover_scene_affordances()
			var json_affs: Array[Dictionary] = []
			for af in raw_affs:
				var ap: Vector3 = af.get("approach_pos", Vector3.ZERO)
				json_affs.append({
					"role": af.get("role", ""),
					"inst_uid": af.get("inst_uid", ""),
					"block_id": af.get("block_id", ""),
					"label": af.get("label", ""),
					"approach_pos": [snappedf(ap.x, 0.01), snappedf(ap.y, 0.01), snappedf(ap.z, 0.01)]
				})
			return {"ok": true, "count": json_affs.size(), "affordances": json_affs}

		"autonomy.step_now":
			if autonomy_director == null:
				return {"ok": false, "msg": "Autonomy director not initialized"}
			if bool(params.get("social_encounter", false)):
				return autonomy_director.trigger_social_encounter_now(
					String(params.get("char_id", "")),
					String(params.get("partner_id", ""))
				)
			return autonomy_director.trigger_autonomous_step_for(
				String(params.get("char_id", "")),
				String(params.get("preferred_role", "")),
				bool(params.get("instant", false))
			)

		"nature.get_status":
			if main_ctrl == null or main_ctrl.get("nature") == null:
				return {"ok": false, "msg": "Nature subsystem not initialized"}
			var ns: Dictionary = main_ctrl.nature.get_status_snapshot()
			var res_shelter: Array[Dictionary] = []
			if scene_loader != null:
				for act_n in scene_loader.resident_actors:
					if is_instance_valid(act_n):
						res_shelter.append({
							"char_id": act_n.char_id,
							"rain_sheltered": scene_loader.is_world_point_rain_sheltered(act_n.position, 0.0),
							"equipped_prop": act_n.equipped_prop_id,
							"auto_rain_umbrella": bool(act_n.get_meta("auto_rain_umbrella", false))
						})
			ns["residents_shelter"] = res_shelter
			return ns

		"nature.set_mode":
			if main_ctrl == null or main_ctrl.get("nature") == null:
				return {"ok": false, "msg": "Nature subsystem not initialized"}
			var updated_n: Dictionary = main_ctrl.nature.apply_rpc_mode(params)
			broadcast_event("nature_mode_changed", updated_n)
			return updated_n

		"item.list":
			if main_ctrl == null or main_ctrl.get("world_session") == null:
				return {"ok": false, "reason": "session_not_ready"}
			var list_filters := {
				"holder_id": String(params.get("holder_id", "")),
				"scene_path": String(params.get("scene_path", "")),
				"location_kind": String(params.get("location_kind", "")),
				"kind": String(params.get("kind", "")),
				"owner_id": String(params.get("owner_id", "")),
				"host_uid": String(params.get("host_uid", "")),
			}
			var listed: Array[Dictionary] = main_ctrl.world_session.item_ledger.list_items(list_filters)
			return {"ok": true, "count": listed.size(), "items": listed}

		"item.get":
			if main_ctrl == null or main_ctrl.get("world_session") == null:
				return {"ok": false, "reason": "session_not_ready"}
			var get_iid := String(params.get("item_id", "")).strip_edges()
			var got_item: Dictionary = main_ctrl.world_session.item_ledger.get_item(get_iid)
			if got_item.is_empty():
				return {"ok": false, "reason": "item_not_found"}
			return {"ok": true, "item": got_item}

		"item.spawn_on_surface":
			if main_ctrl == null or main_ctrl.get("world_session") == null:
				return {"ok": false, "reason": "session_not_ready"}
			var sp_spec := {
				"kind": String(params.get("kind", "book")),
				"title": String(params.get("title", "未命名书籍")),
				"block_id": String(params.get("block_id", "prop_book_stack")),
				"variant": String(params.get("variant", "default")),
				"handheld_prop": String(params.get("handheld_prop", "book")),
				"owner_scope": String(params.get("owner_scope", "private")),
				"owner_id": String(params.get("owner_id", "")),
				"item_id": String(params.get("item_id", "")),
				"total_pages": int(params.get("total_pages", 120)),
				"reading_progress": float(params.get("reading_progress", 0.0)),
			}
			var sp_target := {
				"host_uid": String(params.get("host_uid", "")),
				"local_x": params.get("local_x", 0.0),
				"local_z": params.get("local_z", 0.0),
				"rot_y_rel": params.get("rot_y_rel", 0.0),
				"mirror_x": bool(params.get("mirror_x", false)),
				"pop_tween": bool(params.get("pop_tween", false)),
			}
			if params.has("plane_id"):
				sp_target["plane_id"] = String(params.get("plane_id", ""))
			if params.has("plane_index"):
				sp_target["plane_index"] = params.get("plane_index", 0)
			var sp_item_res: Dictionary = main_ctrl.world_session.commit_item_op(
				scene_loader,
				float(main_ctrl.get("solar_hour")),
				func() -> Dictionary:
					return main_ctrl.world_session.item_ledger.spawn_item_on_surface(scene_loader, sp_spec, sp_target)
			)
			if bool(sp_item_res.get("ok", false)) and main_ctrl.get("pocket_hud") != null:
				main_ctrl.pocket_hud.sync_all_state()
			return sp_item_res

		"item.pickup":
			if main_ctrl == null or main_ctrl.get("world_session") == null:
				return {"ok": false, "reason": "session_not_ready"}
			var pk_cid := String(params.get("char_id", params.get("holder_id", ""))).strip_edges()
			var pk_iid := String(params.get("item_id", "")).strip_edges()
			var pk_hand := bool(params.get("to_hand", true))
			var pk_slot := int(params.get("slot_idx", -1))
			var pk_res: Dictionary = main_ctrl.world_session.commit_item_op(
				scene_loader,
				float(main_ctrl.get("solar_hour")),
				func() -> Dictionary:
					return main_ctrl.world_session.item_ledger.pickup_item(scene_loader, pk_cid, pk_iid, pk_hand, pk_slot)
			)
			if bool(pk_res.get("ok", false)):
				if autonomy_director != null:
					autonomy_director.notify_item_state_changed(pk_iid)
				if main_ctrl.get("pocket_hud") != null:
					main_ctrl.pocket_hud.sync_all_state()
			return pk_res

		"item.stow":
			if main_ctrl == null or main_ctrl.get("world_session") == null:
				return {"ok": false, "reason": "session_not_ready"}
			var st_cid := String(params.get("char_id", params.get("holder_id", ""))).strip_edges()
			var st_iid := String(params.get("item_id", "")).strip_edges()
			var st_slot := int(params.get("slot_idx", -1))
			var st_res: Dictionary = main_ctrl.world_session.commit_item_op(
				scene_loader,
				float(main_ctrl.get("solar_hour")),
				func() -> Dictionary:
					return main_ctrl.world_session.item_ledger.stow_held_item(scene_loader, st_cid, st_iid, st_slot)
			)
			if bool(st_res.get("ok", false)):
				if autonomy_director != null:
					autonomy_director.notify_item_state_changed(st_iid)
				if main_ctrl.get("pocket_hud") != null:
					main_ctrl.pocket_hud.sync_all_state()
			return st_res

		"item.take_from_backpack":
			if main_ctrl == null or main_ctrl.get("world_session") == null:
				return {"ok": false, "reason": "session_not_ready"}
			var tk_cid := String(params.get("char_id", params.get("holder_id", ""))).strip_edges()
			var tk_iid := String(params.get("item_id", "")).strip_edges()
			var tk_res: Dictionary = main_ctrl.world_session.commit_item_op(
				scene_loader,
				float(main_ctrl.get("solar_hour")),
				func() -> Dictionary:
					return main_ctrl.world_session.item_ledger.take_from_backpack(scene_loader, tk_cid, tk_iid)
			)
			if bool(tk_res.get("ok", false)) and main_ctrl.get("pocket_hud") != null:
				main_ctrl.pocket_hud.sync_all_state()
			return tk_res

		"item.place_on_surface":
			if main_ctrl == null or main_ctrl.get("world_session") == null:
				return {"ok": false, "reason": "session_not_ready"}
			var pl_cid := String(params.get("char_id", params.get("holder_id", ""))).strip_edges()
			var pl_iid := String(params.get("item_id", "")).strip_edges()
			var pl_target := {
				"host_uid": String(params.get("host_uid", "")),
				"local_x": params.get("local_x", 0.0),
				"local_z": params.get("local_z", 0.0),
				"rot_y_rel": params.get("rot_y_rel", 0.0),
				"mirror_x": bool(params.get("mirror_x", false)),
				"pop_tween": bool(params.get("pop_tween", false)),
			}
			if params.has("plane_id"):
				pl_target["plane_id"] = String(params.get("plane_id", ""))
			if params.has("plane_index"):
				pl_target["plane_index"] = params.get("plane_index", 0)
			var pl_res: Dictionary = main_ctrl.world_session.commit_item_op(
				scene_loader,
				float(main_ctrl.get("solar_hour")),
				func() -> Dictionary:
					return main_ctrl.world_session.item_ledger.place_item_on_surface(scene_loader, pl_cid, pl_iid, pl_target)
			)
			if bool(pl_res.get("ok", false)):
				if autonomy_director != null:
					autonomy_director.notify_item_state_changed(pl_iid)
				if main_ctrl.get("pocket_hud") != null:
					main_ctrl.pocket_hud.sync_all_state()
			return pl_res

		"item.set_reading_progress":
			if main_ctrl == null or main_ctrl.get("world_session") == null:
				return {"ok": false, "reason": "session_not_ready"}
			var pr_iid := String(params.get("item_id", "")).strip_edges()
			var pr_val := float(params.get("progress", 0.0))
			var pr_reader := String(params.get("reader_id", params.get("char_id", ""))).strip_edges()
			var pr_res: Dictionary = main_ctrl.world_session.commit_item_op(
				scene_loader,
				float(main_ctrl.get("solar_hour")),
				func() -> Dictionary:
					return main_ctrl.world_session.item_ledger.set_reading_progress(pr_iid, pr_val, pr_reader)
			)
			if bool(pr_res.get("ok", false)) and main_ctrl.get("pocket_hud") != null:
				main_ctrl.pocket_hud.sync_all_state()
			return pr_res

		"item.move_in_backpack":
			if main_ctrl == null or main_ctrl.get("world_session") == null:
				return {"ok": false, "reason": "session_not_ready"}
			var mv_cid := String(params.get("char_id", params.get("holder_id", ""))).strip_edges()
			var mv_iid := String(params.get("item_id", "")).strip_edges()
			var mv_slot := int(params.get("slot_idx", 0))
			var mv_res: Dictionary = main_ctrl.world_session.commit_item_op(
				scene_loader,
				float(main_ctrl.get("solar_hour")),
				func() -> Dictionary:
					return main_ctrl.world_session.item_ledger.move_backpack_item(mv_cid, mv_iid, mv_slot)
			)
			if bool(mv_res.get("ok", false)) and main_ctrl.get("pocket_hud") != null:
				main_ctrl.pocket_hud.sync_all_state()
			return mv_res

		"item.sort_backpack":
			if main_ctrl == null or main_ctrl.get("world_session") == null:
				return {"ok": false, "reason": "session_not_ready"}
			var sr_cid := String(params.get("char_id", params.get("holder_id", ""))).strip_edges()
			var sr_res: Dictionary = main_ctrl.world_session.commit_item_op(
				scene_loader,
				float(main_ctrl.get("solar_hour")),
				func() -> Dictionary:
					return main_ctrl.world_session.item_ledger.auto_sort_backpack(sr_cid)
			)
			if bool(sr_res.get("ok", false)) and main_ctrl.get("pocket_hud") != null:
				main_ctrl.pocket_hud.sync_all_state()
			return sr_res

		"journal.list":
			if main_ctrl == null or main_ctrl.get("world_session") == null:
				return {"ok": false, "reason": "session_not_ready"}
			var jl_cid := String(params.get("char_id", "")).strip_edges()
			var jl_limit := int(params.get("limit", 48))
			var jl_kind := String(params.get("kind", "")).strip_edges()
			var jl_entries: Array[Dictionary] = main_ctrl.world_session.journal_ledger.query_entries(jl_cid, jl_limit, jl_kind)
			return {"ok": true, "count": jl_entries.size(), "entries": jl_entries}

		"world.emit_custom_event":
			var ev_name: String = String(params.get("event_name", "custom"))
			var pl: Dictionary = params.get("payload", {}) if params.get("payload", null) is Dictionary else {}
			broadcast_event("custom", {"event_name": ev_name, "payload": pl, "tick_ms": Time.get_ticks_msec()})
			return {"ok": true, "event_name": ev_name}

	return {"_rpc_error": {"code": -32601, "message": "Method not found: " + method}}
