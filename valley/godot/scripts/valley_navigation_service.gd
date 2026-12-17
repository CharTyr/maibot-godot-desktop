extends RefCounted
## Mai Valley · 多居民共享跨门/多航点导航服务（面向 preload 使用，不依赖全局 class_name 缓存）
## 将跨门切换与到达后续回调从单槽 RPC 守护中解耦出来，按 char_id.to_lower() 独立追踪，
## 支持多位居民并发跨门互不覆盖，并通过 scene_epoch 精确丢弃过期回调。

signal portal_crossed(char_id: String, from_scene: String, to_scene: String, portal_uid: String)
signal portal_failed(char_id: String, reason: String)
signal continuation_ready(char_id: String, continuation: Dictionary, actor: ValleyResidentActor)
signal navigation_arrived(char_id: String, final_pos: Vector3, arrived: bool, nav_meta: Dictionary)

# char_id_lower -> { char_id, from_scene, to_scene, portal_uid, carried_prop, continuation, epoch, wait_frames }
var _pending_portals: Dictionary = {}
var _active_nav_epochs: Dictionary = {} # char_id_lower -> int
var _scene_epoch: int = 0
var _current_scene_path: String = ""


static func _resolve_epoch(scene_epochs: Variant, scene_path: String = "") -> int:
	if scene_epochs is int:
		return int(scene_epochs)
	if scene_epochs is Dictionary:
		var d: Dictionary = scene_epochs as Dictionary
		if not scene_path.is_empty() and d.has(scene_path):
			return int(d[scene_path])
		if d.has("epoch"):
			return int(d["epoch"])
		if d.has("current"):
			return int(d["current"])
	return 0


func get_scene_epoch() -> int:
	return _scene_epoch


func bump_scene_epoch() -> int:
	_scene_epoch += 1
	return _scene_epoch


func clear_all() -> void:
	_pending_portals.clear()
	_active_nav_epochs.clear()


func has_pending_portal(cid: String) -> bool:
	return _pending_portals.has(cid.strip_edges().to_lower())


func get_pending_portal(cid: String) -> Dictionary:
	var key: String = cid.strip_edges().to_lower()
	if not _pending_portals.has(key):
		return {}
	return (_pending_portals[key] as Dictionary).duplicate(true)


func get_pending_portal_count() -> int:
	return _pending_portals.size()


func get_all_pending_portals() -> Dictionary:
	return _pending_portals.duplicate(true)


func cancel_for(cid: String) -> bool:
	var key: String = cid.strip_edges().to_lower()
	if key.is_empty():
		return false
	var existed: bool = _pending_portals.has(key) or _active_nav_epochs.has(key)
	_pending_portals.erase(key)
	_active_nav_epochs.erase(key)
	return existed


func queue_portal_transition(
	char_id: String,
	from_scene: String,
	to_scene: String,
	portal_uid: String,
	carried_prop: String,
	continuation: Dictionary,
	epoch: int,
	wait_frames: int = 2
) -> Dictionary:
	var cid: String = char_id.strip_edges().to_lower()
	if cid.is_empty() or to_scene.is_empty():
		return {"ok": false, "reason": "invalid_portal_transition"}
	var entry: Dictionary = {
		"char_id": char_id,
		"from_scene": from_scene,
		"to_scene": to_scene,
		"portal_uid": portal_uid,
		"carried_prop": carried_prop,
		"continuation": continuation.duplicate(true),
		"epoch": epoch,
		"wait_frames": maxi(0, wait_frames),
	}
	_pending_portals[cid] = entry
	return {"ok": true, "char_id": char_id, "entry": entry.duplicate(true)}


func request_navigate(
	actor: ValleyResidentActor,
	target_pos: Vector3,
	target_scene: String,
	nav_meta: Dictionary,
	nav_graph: ValleyNavGraph3D,
	loader: ValleySceneLoader,
	scene_epochs: Variant = 0
) -> Dictionary:
	if actor == null or not is_instance_valid(actor) or loader == null:
		return {"ok": false, "reason": "actor_or_loader_missing"}

	var cid: String = actor.char_id.strip_edges().to_lower()
	var cur_scene: String = loader.current_scene_path
	_current_scene_path = cur_scene
	var epoch: int = _resolve_epoch(scene_epochs, cur_scene) if not (scene_epochs is int and int(scene_epochs) < 0) else _scene_epoch
	var route_owner: String = String(nav_meta.get("owner", "scheduler")).strip_edges().to_lower()
	if route_owner.is_empty():
		route_owner = "scheduler"
	var speed_m_s: float = clampf(float(nav_meta.get("speed_m_s", 4.6)), 1.2, 14.0)
	var instant: bool = bool(nav_meta.get("instant", false))
	var target_uid: String = String(nav_meta.get("target_uid", "")).strip_edges()
	var want_cross: bool = (not target_scene.is_empty()) and (target_scene != cur_scene)

	# Stand up cleanly if seated before navigating.
	if actor.is_seated_or_seating():
		var prev_seat: Node3D = actor.occupied_seat_node
		var safe_p: Vector3 = loader.resolve_safe_seat_stand_pos(
			prev_seat, actor.current_anchor_pos, actor.seat_facing_deg, actor.last_stand_pos
		)
		actor.last_stand_pos = safe_p
		actor.stand_up_to(safe_p, true)
		if loader.capability_bus != null and prev_seat != null:
			loader.capability_bus.notify_seat_occupancy(loader, prev_seat, false, actor.char_id)
	elif actor.state == ValleyResidentActor.State.HOPPING_TO_STAND:
		actor.stand_up_to(actor.last_stand_pos, true)

	if want_cross:
		if nav_graph == null or not nav_graph.is_baked:
			return {"ok": false, "reason": "nav_graph_not_baked", "target_scene": target_scene}
		var prep_cb: Callable = nav_meta.get("prepare_destination", Callable()) as Callable if nav_meta.get("prepare_destination", null) is Callable else Callable()
		var portal_d: Dictionary = nav_graph.find_portal_leading_to_target(loader, actor.current_anchor_pos, target_scene, target_uid, prep_cb)
		if portal_d.is_empty():
			return {"ok": false, "reason": "no_portal_to_scene", "target_scene": target_scene}
		var p_uid: String = String(portal_d.get("portal_uid", ""))
		var p_to: String = String(portal_d.get("portal_to", target_scene))
		if loader.capability_bus != null and not loader.capability_bus.can_use_portal(loader, p_uid, p_to):
			return {"ok": false, "reason": "portal_unavailable", "portal_uid": p_uid}
		var leg1: Dictionary = nav_graph.find_path_world(loader.get_world_3d(), actor.current_anchor_pos, portal_d["approach_pos"], true)
		var raw_wps1: Array = leg1.get("waypoints", [])
		if not bool(leg1.get("ok", false)) or bool(leg1.get("partial", false)) or raw_wps1.is_empty():
			return {"ok": false, "reason": "portal_path_blocked", "portal_uid": p_uid}
		var wps1: Array[Vector3] = []
		wps1.assign(raw_wps1)
		var cross_meta: Dictionary = nav_meta.duplicate(true)
		# Use scheduler_cross_portal when owned by scheduler so daemon's legacy cross_portal listener never double-handles it.
		cross_meta["kind"] = "scheduler_cross_portal" if route_owner == "scheduler" else "cross_portal"
		cross_meta["owner"] = route_owner
		cross_meta["portal_uid"] = p_uid
		cross_meta["portal_to"] = p_to
		cross_meta["from_scene"] = cur_scene
		cross_meta["nav_epoch"] = epoch
		if route_owner == "scheduler":
			# Keep target_uid inside continuation only so daemon's generic post-action hook is a guaranteed no-op.
			cross_meta.erase("target_uid")
			cross_meta["portal_target_uid"] = target_uid
		if not cross_meta.has("continuation"):
			cross_meta["continuation"] = {
				"target_pos": target_pos,
				"target_uid": target_uid,
				"action": String(nav_meta.get("action", "")),
				"meta": nav_meta.duplicate(true),
			}
		_active_nav_epochs[cid] = epoch
		actor.follow_nav_waypoints(wps1, speed_m_s, instant, cross_meta)
		return {
			"ok": true,
			"cross_scene": true,
			"char_id": actor.char_id,
			"via_portal": p_uid,
			"portal_to": p_to,
			"epoch": epoch,
			"length_m": float(leg1.get("length_m", 0.0)),
			"waypoints": wps1,
		}

	var wps: Array[Vector3] = []
	var length_m: float = actor.current_anchor_pos.distance_to(target_pos)
	if nav_graph != null and nav_graph.is_baked:
		var smooth_flag: bool = bool(nav_meta.get("smooth", true))
		var route: Dictionary = nav_graph.find_path_world(loader.get_world_3d(), actor.current_anchor_pos, target_pos, smooth_flag)
		var raw_wps: Array = route.get("waypoints", [])
		if not bool(route.get("ok", false)):
			return {"ok": false, "reason": String(route.get("reason", "path_failed"))}
		if bool(route.get("partial", false)) or raw_wps.is_empty():
			return {"ok": false, "reason": "path_blocked_partial", "partial": true}
		if absf((raw_wps.back() as Vector3).y - target_pos.y) > ValleyResidentActor.ARRIVAL_HEIGHT_M + 0.38:
			return {"ok": false, "reason": "wrong_level"}
		wps.assign(raw_wps)
		length_m = float(route.get("length_m", length_m))
	else:
		wps = [target_pos]

	var local_meta: Dictionary = nav_meta.duplicate(true)
	if not local_meta.has("kind"):
		local_meta["kind"] = "navigate_to"
	local_meta["owner"] = route_owner
	local_meta["nav_epoch"] = epoch
	_active_nav_epochs[cid] = epoch
	actor.follow_nav_waypoints(wps, speed_m_s, instant, local_meta)
	return {
		"ok": true,
		"cross_scene": false,
		"char_id": actor.char_id,
		"epoch": epoch,
		"length_m": snappedf(length_m, 0.01),
		"waypoints": wps,
	}


func on_actor_navigation_completed(
	actor: ValleyResidentActor,
	final_pos: Vector3,
	arrived: bool,
	nav_meta: Dictionary,
	loader: ValleySceneLoader,
	main_ctrl: Node,
	current_epoch: int = -1,
	expected_owner: String = ""
) -> Dictionary:
	if actor == null or not is_instance_valid(actor):
		return {"ok": false, "reason": "actor_missing"}
	if not expected_owner.is_empty():
		var meta_owner: String = String(nav_meta.get("owner", "")).strip_edges().to_lower()
		if meta_owner != expected_owner.strip_edges().to_lower():
			return {"ok": false, "ignored": true, "reason": "owner_mismatch"}
	var cid: String = actor.char_id.strip_edges().to_lower()
	var check_epoch: int = current_epoch if current_epoch >= 0 else _scene_epoch
	if nav_meta.has("nav_epoch") and int(nav_meta["nav_epoch"]) != check_epoch:
		return {"ok": false, "stale": true, "reason": "stale_epoch"}
	if _active_nav_epochs.has(cid) and nav_meta.has("nav_epoch") and int(_active_nav_epochs[cid]) != int(nav_meta["nav_epoch"]):
		return {"ok": false, "stale": true, "reason": "stale_epoch"}

	_active_nav_epochs.erase(cid)
	emit_signal("navigation_arrived", actor.char_id, final_pos, arrived, nav_meta.duplicate(true))

	var kind_s: String = String(nav_meta.get("kind", ""))
	if not arrived:
		var fail_reason: String = String(nav_meta.get("reason", "cancelled"))
		if kind_s in ["cross_portal", "scheduler_cross_portal"] and fail_reason != "replaced":
			emit_signal("portal_failed", actor.char_id, fail_reason)
		return {"ok": false, "arrived": false, "reason": fail_reason}

	if kind_s in ["cross_portal", "scheduler_cross_portal"]:
		var from_sc: String = String(nav_meta.get("from_scene", loader.current_scene_path if loader != null else ""))
		var to_sc: String = String(nav_meta.get("portal_to", ""))
		var portal_uid: String = String(nav_meta.get("portal_uid", ""))
		var carried_prop: String = actor.equipped_prop_id
		if bool(actor.get_meta("auto_rain_umbrella", false)):
			carried_prop = ""
		if to_sc.is_empty():
			emit_signal("portal_failed", actor.char_id, "missing_portal_target")
			return {"ok": false, "reason": "missing_portal_target"}
		if loader != null and loader.capability_bus != null and not loader.capability_bus.can_use_portal(loader, portal_uid, to_sc):
			emit_signal("portal_failed", actor.char_id, "portal_unavailable")
			return {"ok": false, "reason": "portal_unavailable"}

		var use_epoch: int = _scene_epoch
		var cont: Dictionary = nav_meta.get("continuation", {}) as Dictionary if nav_meta.get("continuation", null) is Dictionary else {}
		queue_portal_transition(actor.char_id, from_sc, to_sc, portal_uid, carried_prop, cont, use_epoch, int(nav_meta.get("wait_frames", 2)))

		var allow_cam_switch: bool = bool(nav_meta.get("auto_switch_scene", true))
		if allow_cam_switch and not bool(nav_meta.get("force_scene_switch", false)) and main_ctrl != null:
			var rt_nav = main_ctrl.get("gameplay_runtime")
			if rt_nav != null and rt_nav.get("household") != null:
				var flw_id := String(rt_nav.get("household").get("follow_resident_id")).strip_edges().to_lower()
				if not flw_id.is_empty() and flw_id != cid:
					allow_cam_switch = false
		if allow_cam_switch and main_ctrl != null and loader != null and loader.current_scene_path != to_sc:
			if main_ctrl.has_method("load_scene_by_path"):
				var epoch_before_load: int = _scene_epoch
				var loaded_ok: bool = bool(main_ctrl.call("load_scene_by_path", to_sc, false, portal_uid))
				if not loaded_ok:
					_pending_portals.erase(cid)
					emit_signal("portal_failed", actor.char_id, "scene_load_failed")
					return {"ok": false, "reason": "scene_load_failed"}
				# Only advance scene epoch here if load_scene_by_path did not already invoke on_scene_switched synchronously.
				if _scene_epoch == epoch_before_load:
					on_scene_switched(to_sc, loader, main_ctrl)
		return {"ok": true, "portal_queued": true, "char_id": actor.char_id, "to_scene": to_sc}

	return {"ok": true, "arrived": true, "char_id": actor.char_id}


func on_scene_switched(
	new_scene_path: String,
	_loader: ValleySceneLoader,
	_main_ctrl: Node,
	explicit_epoch: int = -1
) -> Dictionary:
	_current_scene_path = new_scene_path
	_scene_epoch = explicit_epoch if explicit_epoch >= 0 else (_scene_epoch + 1)
	_active_nav_epochs.clear()

	var dropped: Array[String] = []
	var kept: Array[String] = []
	var keys: Array = _pending_portals.keys()
	for ck in keys:
		var cid: String = String(ck)
		var job: Dictionary = _pending_portals[cid] as Dictionary
		if String(job.get("to_scene", "")) == new_scene_path:
			# Adopt the freshly arrived scene epoch so all residents crossing into this scene execute cleanly.
			job["epoch"] = _scene_epoch
			_pending_portals[cid] = job
			kept.append(cid)
		else:
			_pending_portals.erase(cid)
			dropped.append(cid)
			emit_signal("portal_failed", String(job.get("char_id", cid)), "scene_changed")

	return {
		"ok": true,
		"scene_path": new_scene_path,
		"scene_epoch": _scene_epoch,
		"kept": kept,
		"dropped": dropped,
	}


func tick_pending_portals(
	loader: ValleySceneLoader,
	main_ctrl: Node,
	scene_epoch_override: int = -1
) -> Array[Dictionary]:
	var results: Array[Dictionary] = []
	if _pending_portals.is_empty():
		return results

	var expected_epoch: int = scene_epoch_override if scene_epoch_override >= 0 else _scene_epoch
	var keys: Array = _pending_portals.keys()
	var arrival_slot_idx: int = 0

	for ck in keys:
		var cid: String = String(ck)
		if not _pending_portals.has(cid):
			continue
		var job: Dictionary = _pending_portals[cid] as Dictionary
		var rem_frames: int = int(job.get("wait_frames", 0)) - 1
		if rem_frames > 0:
			job["wait_frames"] = rem_frames
			_pending_portals[cid] = job
			continue

		_pending_portals.erase(cid)
		var orig_cid: String = String(job.get("char_id", cid))
		var job_epoch: int = int(job.get("epoch", -1))
		if job_epoch != expected_epoch:
			emit_signal("portal_failed", orig_cid, "stale_epoch")
			results.append({"ok": false, "char_id": orig_cid, "reason": "stale_epoch"})
			continue

		if loader == null:
			emit_signal("portal_failed", orig_cid, "loader_missing")
			results.append({"ok": false, "char_id": orig_cid, "reason": "loader_missing"})
			continue

		var to_sc: String = String(job.get("to_scene", ""))
		if loader.current_scene_path != to_sc:
			emit_signal("portal_failed", orig_cid, "scene_changed")
			results.append({"ok": false, "char_id": orig_cid, "reason": "scene_changed"})
			continue

		var nav_g: ValleyNavGraph3D = null
		if main_ctrl != null:
			if main_ctrl.has_method("ensure_nav_graph_baked_now"):
				main_ctrl.call("ensure_nav_graph_baked_now")
			nav_g = main_ctrl.get("nav_graph") as ValleyNavGraph3D

		var entry_pos: Vector3 = _resolve_portal_entry_pos(loader, nav_g, job, arrival_slot_idx)
		arrival_slot_idx += 1

		var cam_p: float = float(main_ctrl.get("cam_pitch_deg")) if (main_ctrl != null and ("cam_pitch_deg" in main_ctrl)) else -28.5
		var cam_y: float = float(main_ctrl.get("cam_yaw_deg")) if (main_ctrl != null and ("cam_yaw_deg" in main_ctrl)) else 0.0
		var arrived_actor: ValleyResidentActor = loader.ensure_resident_present(orig_cid, entry_pos, cam_p, cam_y)
		if arrived_actor == null or arrived_actor.char_id.to_lower() != cid:
			emit_signal("portal_failed", orig_cid, "missing_resident")
			results.append({"ok": false, "char_id": orig_cid, "reason": "missing_resident"})
			continue

		var from_sc: String = String(job.get("from_scene", ""))
		if not from_sc.begins_with("guest://") and not to_sc.begins_with("guest://"):
			if main_ctrl != null and main_ctrl.get("world_session") != null:
				var ws = main_ctrl.get("world_session")
				ws.transfer(arrived_actor.char_id, to_sc)

		var carried_prop: String = String(job.get("carried_prop", ""))
		if not carried_prop.is_empty() and loader.catalog != null:
			arrived_actor.equip_handheld_prop(loader.catalog, carried_prop)
		elif arrived_actor.held_item_id.is_empty():
			arrived_actor.unequip_handheld_prop()

		var p_uid: String = String(job.get("portal_uid", ""))
		var cont: Dictionary = job.get("continuation", {}) as Dictionary if job.get("continuation", null) is Dictionary else {}
		emit_signal("portal_crossed", arrived_actor.char_id, from_sc, to_sc, p_uid)
		if not cont.is_empty():
			emit_signal("continuation_ready", arrived_actor.char_id, cont.duplicate(true), arrived_actor)

		results.append({
			"ok": true,
			"char_id": arrived_actor.char_id,
			"from_scene": from_sc,
			"to_scene": to_sc,
			"portal_uid": p_uid,
			"entry_pos": entry_pos,
			"continuation": cont.duplicate(true),
		})

	return results


func _resolve_portal_entry_pos(
	loader: ValleySceneLoader,
	nav_g: ValleyNavGraph3D,
	job: Dictionary,
	slot_idx: int
) -> Vector3:
	var entry_pos: Vector3 = Vector3(0.0, 0.0, 3.6)
	var from_sc: String = String(job.get("from_scene", ""))
	var p_uid: String = String(job.get("portal_uid", ""))

	if loader.is_indoor_scene and not loader.room_spec.is_empty():
		var dx: float = RoomShellBuilder.entrance_x(loader.room_spec)
		var hd: float = RoomShellBuilder.front_z(loader.room_spec)
		entry_pos = Vector3(dx, 0.0, hd - 1.05)
		for door in RoomShellBuilder.doors(loader.room_spec):
			if String(door.get("target", "")) == from_sc:
				entry_pos = RoomShellBuilder.room_door_foot(loader.room_spec, String(door.get("side", "")))
		if p_uid == "floor_stairs":
			entry_pos = RoomShellBuilder.stair_foot(loader.room_spec)
	elif nav_g != null and nav_g.is_baked:
		var portals: Array[Dictionary] = nav_g.collect_active_scene_portals(loader, Vector3.ZERO)
		for portal in portals:
			if String(portal.get("portal_to", "")) == from_sc:
				entry_pos = portal["approach_pos"]
				break

	# Offset concurrent arrivals slightly along X so two residents entering the same door never overlap.
	if slot_idx > 0:
		var side_sign: float = 1.0 if (slot_idx % 2 == 1) else -1.0
		var ring_step: float = float((slot_idx + 1) / 2) * 0.72
		entry_pos.x += side_sign * ring_step

	if nav_g != null and nav_g.is_baked:
		var e_idx: int = nav_g.find_nearest_walkable_index(entry_pos, 2.5)
		if e_idx >= 0:
			entry_pos = nav_g.index_to_world(e_idx)

	return entry_pos
