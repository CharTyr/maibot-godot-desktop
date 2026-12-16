extends SceneTree
## Godot --headless --audio-driver Dummy --fixed-fps 30 --path valley/godot --script res://tools/resident_touch_check.gd -- --volatile-world
## 任务 1 输入回归：覆盖站立、正走向预约座位、已经坐下、点空地、点头像及原有起坐指令。

var checks := 0
var failures := 0
var g
var hud: ValleyPocketHud
var loader: ValleySceneLoader


func _initialize() -> void:
	if not OS.get_cmdline_user_args().has("--volatile-world"):
		print("Run with -- --volatile-world")
		quit(1)
		return
	call_deferred("_run")


func _check(ok: bool, label: String) -> void:
	checks += 1
	print(("PASS " if ok else "FAIL ") + label)
	if not ok:
		failures += 1


func _frames(count: int) -> void:
	for _i in range(count):
		await process_frame


func _push_left_click(point: Vector2) -> void:
	var motion := InputEventMouseMotion.new()
	motion.position = point
	root.push_input(motion, true)
	for down in [true, false]:
		var mouse := InputEventMouseButton.new()
		mouse.position = point
		mouse.button_index = MOUSE_BUTTON_LEFT
		mouse.pressed = down
		root.push_input(mouse, true)
	await _frames(3)


func _click_control(ctrl: Control) -> void:
	await _push_left_click(ctrl.get_global_rect().get_center())


func _cmd_id() -> String:
	var v: Variant = g.get("command_resident_id")
	return String(v) if v is String else "__missing__"


func _cmd_actor() -> Variant:
	return g.call("get_command_resident") if g.has_method("get_command_resident") else null


func _touch_count(act: ValleyResidentActor) -> int:
	var v: Variant = act.get("light_touch_count")
	return int(v) if v is int else -1


func _find_actor(cid: String) -> ValleyResidentActor:
	for act in loader.resident_actors:
		if is_instance_valid(act) and act.char_id == cid:
			return act
	return null


func _is_override_active(cid: String) -> bool:
	var snap: Dictionary = g.autonomy_director.get_status_snapshot()
	for r in snap.get("residents", []):
		if String(r.get("char_id", "")) == cid:
			return bool(r.get("external_override_active", false))
	return false


func _has_touch_perception_event(cid: String) -> bool:
	var snap: Dictionary = g.autonomy_director.get_status_snapshot()
	for ev in snap.get("recent_events", []):
		if String(ev.get("kind", "")) == "player_light_touch" and String(ev.get("actor", "")) == cid:
			return true
	return false


func _find_empty_ground_screen_point() -> Vector2:
	var sz := Vector2(root.size)
	for py in [sz.y * 0.52, sz.y * 0.62, sz.y * 0.72, sz.y * 0.42]:
		for px in [sz.x * 0.22, sz.x * 0.50, sz.x * 0.76, sz.x * 0.34, sz.x * 0.64]:
			var pt := Vector2(px, py)
			if g._raycast_resident(pt) != null:
				continue
			if not g._portal_hit(pt).is_empty():
				continue
			if not g._raycast_functional_asset(pt).is_empty():
				continue
			return pt
	return Vector2(sz.x * 0.5, sz.y * 0.6)


func _find_portrait_button_for(cid: String) -> Button:
	var want_name: String = hud._char_display_name(cid)
	for ch in hud.top_right_portraits_box.get_children():
		if ch == hud.btn_residents:
			continue
		if ch is Button and (ch as Button).tooltip_text == want_name:
			return ch as Button
	return null


func _all_portraits_normal() -> bool:
	for ch in hud.top_right_portraits_box.get_children():
		if ch == hud.btn_residents:
			continue
		if ch.get("tone") != "normal":
			return false
	return true


func _run() -> void:
	root.size = Vector2i(1320, 828)
	g = load("res://scenes/main.tscn").instantiate()
	root.add_child(g)
	g.autonomy_director.set_enabled(false)
	hud = g.pocket_hud
	loader = g.scene_loader
	await _frames(8)

	# 构建干净的室内验收场景：宽敞地面 + 一张长椅 + 两位站立居民（clover 与椅子保持步行距离）
	var room_data := {
		"type": "indoor",
		"room_spec": {
			"width_m": 16,
			"depth_m": 10,
			"wall_height_m": 4,
			"theme": "oak_warm",
			"door_x": 0
		},
		"blocks": [
			{
				"id": "ugc_cushioned_bench",
				"inst_uid": "bench_touch",
				"pos": [3.2, 0.0, -0.4],
				"rot_y": 0.0,
				"ugc_params": {"width_m": 2.4}
			}
		],
		"residents_ref": [
			{"sprite": "clover_front.png", "pos": [-3.0, 0.0, 1.2]},
			{"sprite": "marina_front.png", "pos": [-5.2, 0.0, -1.6]}
		]
	}
	loader.load_scene_from_dict(room_data, "user://resident_touch_check.json", -30.0, 0.0)
	g._post_scene_loaded_sync()
	await _frames(10)
	g.rebake_nav_graph_now(ValleyNavGraph3D.DEFAULT_STEP_M)
	await _frames(6)

	var clover := _find_actor("clover")
	var marina := _find_actor("marina")
	var bench_rec: Dictionary = loader.find_record_by_uid("bench_touch")
	_check(clover != null and marina != null and not bench_rec.is_empty(), "setup room with two residents and bench")
	if clover == null or marina == null or bench_rec.is_empty():
		quit(1)
		return

	# 0. 初始状态：未选中指令对象，伙伴卡关闭，刷新卡片不自动填充指令对象
	_check(not hud.is_resident_card_open, "initial card closed")
	_check(_cmd_id() == "" and _cmd_actor() == null, "initial command target empty")
	hud._refresh_resident_card_contents()
	hud.sync_all_state()
	_check(_cmd_id() == "", "hud refresh keeps initial command target empty")
	_check(_all_portraits_normal(), "initial portraits unhighlighted")

	# 1. 站立时左键实际命中居民
	var stand_pt: Vector2 = g._world_to_screen(clover.pick_body.global_position)
	_check(g._raycast_resident(stand_pt) == clover, "standing click ray hits clover")
	var diary_before := hud.diary_entries.size()
	await _push_left_click(stand_pt)

	_check(clover.state == ValleyResidentActor.State.STANDING, "standing tap keeps standing posture")
	_check(clover._greet_hop_timer > 0.0, "standing tap triggers light hop")
	_check(not clover.active_bubble_info.is_empty() and String(clover.active_bubble_info.get("text", "")) == "", "standing tap shows icon-only feedback")
	_check(_touch_count(clover) == 1, "standing tap records perception count")
	_check(_has_touch_perception_event(clover.char_id), "standing tap logs passive perception event")
	_check(not _is_override_active(clover.char_id), "standing tap does not trigger external override")
	_check(_cmd_id() == clover.char_id and _cmd_actor() == clover, "standing tap selects command target")
	_check(not hud.is_resident_card_open, "standing tap keeps resident card closed")
	var clover_portrait := _find_portrait_button_for(clover.char_id)
	_check(clover_portrait != null and clover_portrait.get("tone") == "mint", "standing tap highlights portrait")
	_check(hud.diary_entries.size() == diary_before, "standing tap does not append fake diary entry")

	# 等站立小跳结束并清掉旧气泡，再进入走路测试
	await _frames(15)
	clover.clear_pixel_bubble()
	await _frames(2)

	# 2. 正走向预约座位时左键实际命中居民
	g.autonomy_director.set_enabled(true)
	var step_res: Dictionary = g.autonomy_director.trigger_autonomous_step_for(clover.char_id, "rest_seat", false)
	_check(bool(step_res.get("ok", false)) and clover.state == ValleyResidentActor.State.WALKING, "clover starts walking to reserved seat")
	await _frames(4)
	var prev_waypoints: Array[Vector3] = clover.active_nav_waypoints.duplicate()
	var prev_reserved: String = clover.reserved_socket_uid()
	var prev_job_tag: String = String(clover.active_nav_meta.get("autonomy_job_tag", ""))
	var touch_before_walk := _touch_count(clover)
	_check(not prev_waypoints.is_empty() and not prev_reserved.is_empty() and not prev_job_tag.is_empty(), "walking state has route, job tag, and reserved socket")

	var walk_pt: Vector2 = g._world_to_screen(clover.pick_body.global_position)
	_check(g._raycast_resident(walk_pt) == clover, "walking click ray hits clover")
	await _push_left_click(walk_pt)

	_check(clover.state == ValleyResidentActor.State.WALKING, "walking tap keeps walking state")
	_check(clover._greet_hop_timer == 0.0, "walking tap does not trigger standing hop")
	_check(not clover.active_bubble_info.is_empty() and String(clover.active_bubble_info.get("text", "")) == "", "walking tap shows icon-only feedback")
	_check(_touch_count(clover) == touch_before_walk + 1, "walking tap increments touch perception")
	_check(clover.active_nav_waypoints == prev_waypoints, "walking tap preserves original route")
	_check(clover.reserved_socket_uid() == prev_reserved, "walking tap preserves reserved socket")
	_check(String(clover.active_nav_meta.get("autonomy_job_tag", "")) == prev_job_tag, "walking tap preserves autonomy job tag")
	_check(not _is_override_active(clover.char_id), "walking tap does not trigger external override")
	_check(_cmd_id() == clover.char_id, "walking tap keeps command target selected")
	_check(not hud.is_resident_card_open, "walking tap keeps resident card closed")

	# 推进帧等待她继续沿着原路线走到椅子并坐稳
	var sat_down := false
	for _f in range(260):
		await process_frame
		if clover.state == ValleyResidentActor.State.SITTING:
			sat_down = true
			break
	g.autonomy_director.set_enabled(false)
	_check(sat_down and clover.state == ValleyResidentActor.State.SITTING, "tapped walking resident still reaches seat and sits")
	_check(clover.occupied_socket_uid == prev_reserved and clover.occupied_seat_node == bench_rec.node, "sat down on the originally reserved socket")
	_check(bool(bench_rec.capabilities.state.get("occupied", false)) and (bench_rec.capabilities.state.get("occupant_ids", []) as Array).has(clover.char_id), "bench reports clover occupied after arrival")

	# 3. 已经坐稳后再用真实鼠标左键命中居民
	if clover.state != ValleyResidentActor.State.SITTING:
		# 旧代码可能在走路阶段被打断没能落座，这里兜底把她放到椅子上以独立验证坐姿轻触
		var seat_fb: Dictionary = loader.find_nearest_seat_anchor(bench_rec.node.position, INF, true, clover, bench_rec.node)
		if bool(seat_fb.get("found", false)):
			clover.sit_at_socket(seat_fb, true)
			loader.capability_bus.notify_seat_occupancy(loader, bench_rec.node, true, clover.char_id)
	hud.set_resident_card_open(false)
	clover.clear_pixel_bubble()
	await _frames(6)
	var sit_pos: Vector3 = clover.current_anchor_pos
	var sit_socket: String = clover.occupied_socket_uid
	var sit_node: Node3D = clover.occupied_seat_node
	var touch_before_sit := _touch_count(clover)
	var sit_pt: Vector2 = g._world_to_screen(clover.pick_body.global_position)
	_check(g._raycast_resident(sit_pt) == clover, "sitting click ray hits clover")
	await _push_left_click(sit_pt)

	_check(clover.state == ValleyResidentActor.State.SITTING, "sitting tap keeps sitting posture")
	_check(clover._greet_hop_timer == 0.0, "sitting tap does not trigger standing hop")
	_check(clover.occupied_socket_uid == sit_socket and clover.occupied_seat_node == sit_node, "sitting tap preserves occupied seat")
	_check(clover.current_anchor_pos.distance_to(sit_pos) < 0.001, "sitting tap preserves seat position")
	_check(bool(bench_rec.capabilities.state.get("occupied", false)), "bench remains occupied after sitting tap")
	_check(not clover.active_bubble_info.is_empty() and String(clover.active_bubble_info.get("text", "")) == "", "sitting tap shows icon-only feedback")
	_check(_touch_count(clover) == touch_before_sit + 1, "sitting tap increments touch perception")
	_check(not _is_override_active(clover.char_id), "sitting tap does not trigger external override")
	_check(_cmd_id() == clover.char_id, "sitting tap keeps command target selected")
	_check(not hud.is_resident_card_open, "sitting tap keeps resident card closed")

	# 4. 点空地取消选中；即使伙伴卡刷新或打开，指令对象仍为空
	var empty_pt := _find_empty_ground_screen_point()
	await _push_left_click(empty_pt)
	_check(_cmd_id() == "" and _cmd_actor() == null, "empty ground click clears command target")
	_check(not hud.is_resident_card_open, "empty ground click keeps card closed")
	_check(_all_portraits_normal(), "empty ground click clears portrait highlight")

	hud._refresh_resident_card_contents()
	hud.sync_top_bar()
	hud.sync_all_state()
	_check(_cmd_id() == "" and _cmd_actor() == null, "hud refresh after deselect keeps command target empty")

	# 5. 点头像打开伙伴卡，且不把查看对象变成指令对象
	clover_portrait = _find_portrait_button_for(clover.char_id)
	_check(clover_portrait != null, "clover portrait exists")
	if clover_portrait != null:
		await _click_control(clover_portrait)
		await _frames(10)
		_check(hud.is_resident_card_open and hud.selected_resident_id == clover.char_id, "portrait click opens card for clover")
		_check(_cmd_id() == "", "opening card via portrait does not set command target")

		# 6. 原有明确起身 / 坐下操作仍可用
		await _click_control(hud.btn_res_seat)
		await _frames(15)
		_check(not clover.is_seated_or_seating() and not (bench_rec.capabilities.state.get("occupant_ids", []) as Array).has(clover.char_id), "explicit card stand button stands clover up")
		await _click_control(hud.btn_res_seat)
		await _frames(15)
		_check(clover.is_seated_or_seating() and (bench_rec.capabilities.state.get("occupant_ids", []) as Array).has(clover.char_id), "explicit card seat button seats clover back down")

	# 7. 点另一位居民可切换指令对象；离开当前场景与访客场景下不保留/不设定指令对象
	hud.set_resident_card_open(false)
	await _frames(8)
	var marina_pt: Vector2 = g._world_to_screen(marina.pick_body.global_position)
	_check(g._raycast_resident(marina_pt) == marina, "marina click ray hits marina")
	await _push_left_click(marina_pt)
	_check(_cmd_id() == marina.char_id and not hud.is_resident_card_open, "clicking marina selects marina without opening card")

	# 8. 访客场景下轻触仍有回应，但不将访客设为指令对象
	var bundle: Dictionary = ValleyHomePackage.export_portable_home_bundle(loader, loader.catalog, {}, 1)
	var visit_res: Dictionary = g.visit_home_bundle_dict(bundle)
	await _frames(8)
	_check(bool(visit_res.get("ok", false)) and loader.current_scene_path.begins_with("guest://"), "enter guest bundle scene")
	_check(_cmd_id() == "" and _cmd_actor() == null, "entering guest scene clears command target")
	if not loader.resident_actors.is_empty():
		var guest_act: ValleyResidentActor = loader.resident_actors[0]
		guest_act.clear_pixel_bubble()
		await _frames(2)
		var guest_pt: Vector2 = g._world_to_screen(guest_act.pick_body.global_position)
		_check(g._raycast_resident(guest_pt) == guest_act, "guest click ray hits guest resident")
		var guest_touch_before := _touch_count(guest_act)
		await _push_left_click(guest_pt)
		_check(_touch_count(guest_act) == guest_touch_before + 1 and not guest_act.active_bubble_info.is_empty(), "guest tap responds gently")
		_check(_cmd_id() == "" and _cmd_actor() == null, "guest tap does not set command target")
		_check(not hud.is_resident_card_open, "guest tap keeps card closed")

	g.queue_free()
	await _frames(3)
	print("RESIDENT_TOUCH checks=", checks, " failures=", failures)
	quit(1 if failures else 0)
