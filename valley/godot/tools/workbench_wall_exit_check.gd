extends SceneTree
## Verify dedicated wall-mount separation, auto-aligned no-rotation contract, and reliable build-mode exit.

var failures := 0
var checks := 0


func _initialize() -> void:
	call_deferred("_run")


func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		print("FAIL ", label)


func _key_event(code: Key, alt: bool = false, shift: bool = false, ctrl: bool = false) -> InputEventKey:
	var ev := InputEventKey.new()
	ev.keycode = code
	ev.physical_keycode = code
	ev.pressed = true
	ev.alt_pressed = alt
	ev.shift_pressed = shift
	ev.ctrl_pressed = ctrl
	return ev


func _wheel_event(pos: Vector2, up: bool = true) -> InputEventMouseButton:
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_WHEEL_UP if up else MOUSE_BUTTON_WHEEL_DOWN
	ev.position = pos
	ev.pressed = true
	return ev


func _find_cat_idx(catalog: ValleyCatalog, cat_id: String) -> int:
	for i in range(catalog.categories.size()):
		if String((catalog.categories[i] as Dictionary).get("id", "")) == cat_id:
			return i
	return -1


func _pill_button_texts(wb: SummerhouseWorkbench) -> Array[String]:
	var out: Array[String] = []
	for child in wb.context_actions_box.get_children():
		if child is Button:
			out.append((child as Button).text)
	return out


func _run() -> void:
	var game = load("res://scenes/main.tscn").instantiate()
	game.force_legacy_world = true
	root.add_child(game)
	game.autonomy_director.set_enabled(false)
	await process_frame
	game.load_standalone_scene(1) # 02 indoor parlor
	await physics_frame
	await physics_frame
	await process_frame

	var wb: SummerhouseWorkbench = game.workbench
	var loader: ValleySceneLoader = game.scene_loader
	var catalog: ValleyCatalog = game.catalog

	# --- 1. Build mode exit: Tab, Esc, search focus, sub-modes, exit button ---
	wb.set_workbench_open(true)
	await process_frame
	check(wb.is_open, "workbench opened")
	check(is_instance_valid(wb.btn_exit_workbench), "top bar has exit button")
	check(wb.search_input.focus_mode == Control.FOCUS_CLICK, "search_input uses FOCUS_CLICK")

	root.push_input(_key_event(KEY_TAB))
	await process_frame
	check(not wb.is_open, "Tab exits build mode on first press")
	check(root.gui_get_focus_owner() == null, "Tab does not steal focus into search_input")

	root.push_input(_key_event(KEY_TAB))
	await process_frame
	check(wb.is_open, "Tab re-opens build mode")

	wb.search_input.grab_focus()
	await process_frame
	check(wb.search_input.has_focus(), "search_input focused explicitly")
	root.push_input(_key_event(KEY_ESCAPE))
	await process_frame
	check(not wb.search_input.has_focus() and wb.is_open, "Esc releases search focus first")
	root.push_input(_key_event(KEY_ESCAPE))
	await process_frame
	check(not wb.is_open, "second Esc exits build mode")

	wb.set_workbench_open(true)
	wb.search_input.grab_focus()
	await process_frame
	root.push_input(_key_event(KEY_TAB))
	await process_frame
	check(not wb.is_open and not wb.search_input.has_focus(), "Tab exits even while search_input has focus")

	wb.set_workbench_open(true)
	wb.set_terra_mode(true)
	await process_frame
	check(wb.is_open and wb.is_terra_mode, "entered indoor finishes/terra mode")
	root.push_input(_key_event(KEY_ESCAPE))
	await process_frame
	check(wb.is_open and not wb.is_terra_mode, "Esc backs out of terra mode")
	root.push_input(_key_event(KEY_ESCAPE))
	await process_frame
	check(not wb.is_open, "second Esc closes workbench from build mode")

	wb.set_workbench_open(true)
	wb.set_topology_mode(true)
	await process_frame
	root.push_input(_key_event(KEY_TAB))
	await process_frame
	check(not wb.is_open and not wb.is_topology_mode, "Tab exits directly from topology mode")

	wb.set_workbench_open(true)
	await process_frame
	wb.btn_exit_workbench.pressed.emit()
	await process_frame
	check(not wb.is_open, "exit button closes workbench")

	# --- 2. Wall-mount catalog & drawer distinction ---
	var wall_cat_idx := _find_cat_idx(catalog, "wall_mount")
	check(wall_cat_idx >= 0, "dedicated wall_mount category exists")
	check(String((catalog.categories[catalog.categories.size() - 2] as Dictionary).get("id", "")) == "ugc_procedural", "ugc_procedural stays at -2")
	check(String((catalog.categories[catalog.categories.size() - 1] as Dictionary).get("id", "")) == "ugc_prefab", "ugc_prefab stays at -1")

	var expected_wall_ids: Array[String] = []
	for bid_v in catalog.blocks.keys():
		var bid: String = String(bid_v)
		var bm: Dictionary = catalog.get_block(bid)
		if bool(bm.get("hidden_in_drawer", false)):
			continue
		if catalog.is_wall_mounted(bid):
			expected_wall_ids.append(bid)
			check(not catalog.is_rotatable_block(bid), "wall block non-rotatable: " + bid)
		else:
			check(catalog.is_rotatable_block(bid), "non-wall block rotatable: " + bid)
	check(expected_wall_ids.size() >= 21, "at least 21 wall-mounted items in catalog (got %d)" % expected_wall_ids.size())
	check("in_window_curtains_large" in expected_wall_ids and "ugc_indoor_daylight_window" in expected_wall_ids, "windows in wall-mounted set")

	wb.set_workbench_open(true)
	wb._select_category(wall_cat_idx)
	await process_frame
	check(wb.drawer_items_box.get_child_count() == expected_wall_ids.size(), "wall_mount drawer shows all %d wall items (got %d)" % [expected_wall_ids.size(), wb.drawer_items_box.get_child_count()])
	check(catalog.is_wall_mounted(wb.active_block_id), "active block in wall_mount tab is wall-mounted")

	for non_wall_cat in ["door_window_roof", "wall_surface_prop", "terrain_flora", "indoor_furniture", "kitchen_study"]:
		var ci := _find_cat_idx(catalog, non_wall_cat)
		check(ci >= 0, "category exists: " + non_wall_cat)
		for bid in expected_wall_ids:
			check(not wb._block_belongs_to_drawer_tab(bid, non_wall_cat), "%s excluded from %s" % [bid, non_wall_cat])

	# --- 3. Strict wall-only placement & auto-alignment (indoor walls) ---
	wb._select_category(wall_cat_idx)
	wb._select_block("in_window_curtains_large")
	await process_frame
	check("仅墙挂" in wb.status_label.text and "0°南" not in wb.status_label.text, "status label marks wall-only without compass yaw")

	var empty_rids: Array[RID] = []
	var floor_sp: Vector2 = wb._world_to_screen(Vector3(0.0, 0.0, 2.2))
	var res_floor: Dictionary = wb._compute_smart_placement(floor_sp, "in_window_curtains_large", false, 45.0, 0.0, false, true, empty_rids)
	check(not bool(res_floor.can_commit) and not bool(res_floor.wall_mounted), "window cannot be committed on floor")
	check(String(res_floor.invalid_reason) == "wall_required", "floor rejection reason is wall_required")
	check(is_equal_approx(float(res_floor.rot_y), 0.0), "off-wall preview ignores manual rot_y")

	var count_before_bad_place := loader.spawned_records.size()
	var open_back_sp: Vector2 = wb._world_to_screen(Vector3(3.5, 3.85, -float(loader.room_spec.depth_m) * 0.5))
	var res_back: Dictionary = wb._compute_smart_placement(open_back_sp, "in_window_curtains_large", false, 135.0, 0.0, false, false, empty_rids)
	check(bool(res_back.can_commit) and bool(res_back.wall_mounted), "window snaps validly to open indoor back wall")
	check(String(res_back.attached_face) == "back", "indoor back wall records attached_face=back")
	check(is_equal_approx(float(res_back.rot_y), 0.0), "back wall auto-orients rot_y=0 (got %s)" % str(res_back.rot_y))

	# Wall spot overlapping hearth chimney: blocked normally, allowed with Alt kitbash ON wall
	var hearth_wall_sp: Vector2 = wb._world_to_screen(Vector3(-0.5, 3.0, -float(loader.room_spec.depth_m) * 0.5))
	var res_hearth_block: Dictionary = wb._compute_smart_placement(hearth_wall_sp, "in_window_curtains_large", false, 0.0, 0.0, false, false, empty_rids)
	check(bool(res_hearth_block.wall_mounted) and not bool(res_hearth_block.can_commit) and String(res_hearth_block.invalid_reason) == "overlap", "wall overlap blocked without Alt")
	var res_hearth_alt: Dictionary = wb._compute_smart_placement(hearth_wall_sp, "in_window_curtains_large", false, 0.0, 0.0, false, true, empty_rids)
	check(bool(res_hearth_alt.wall_mounted) and bool(res_hearth_alt.can_commit), "Alt kitbash still works ON a wall")
	var back_wall_sp: Vector2 = open_back_sp

	# Tilt camera right to expose inner left wall, then verify auto-orientation to +90 deg
	game.cam_latched_yaw_offset_deg = 12.0
	game.cam_current_yaw_offset_deg = 12.0
	game.cam_yaw_deg = game.cam_base_yaw_deg + 12.0
	game._snap_camera_to_texel_grid()
	await process_frame
	var hx := float(loader.room_spec.width_m) * 0.5
	var left_wall_sp: Vector2 = wb._world_to_screen(Vector3(-hx + 0.02, 3.0, -1.0))
	var res_left: Dictionary = wb._compute_smart_placement(left_wall_sp, "wall_painting_landscape", false, 225.0, 0.0, false, false, empty_rids)
	check(bool(res_left.wall_mounted) and String(res_left.attached_face) == "left", "painting snaps to indoor left wall")
	check(is_equal_approx(float(res_left.rot_y), 90.0), "left wall auto-orients rot_y=90 (got %s)" % str(res_left.rot_y))

	# Tilt camera left to expose inner right wall, verify auto-orientation to -90 deg
	game.cam_latched_yaw_offset_deg = -12.0
	game.cam_current_yaw_offset_deg = -12.0
	game.cam_yaw_deg = game.cam_base_yaw_deg - 12.0
	game._snap_camera_to_texel_grid()
	await process_frame
	var right_wall_sp: Vector2 = wb._world_to_screen(Vector3(hx - 0.02, 3.0, -1.0))
	var res_right: Dictionary = wb._compute_smart_placement(right_wall_sp, "wall_painting_landscape", false, 45.0, 0.0, false, false, empty_rids)
	check(bool(res_right.wall_mounted) and String(res_right.attached_face) == "right", "painting snaps to indoor right wall")
	check(is_equal_approx(float(res_right.rot_y), -90.0), "right wall auto-orients rot_y=-90 (got %s)" % str(res_right.rot_y))

	# Reset camera straight
	game.cam_latched_yaw_offset_deg = 0.0
	game.cam_current_yaw_offset_deg = 0.0
	game.cam_yaw_deg = game.cam_base_yaw_deg
	game._snap_camera_to_texel_grid()
	await process_frame

	# --- 4. Manual rotation disabled for wall-only items, kept for floor items ---
	wb._select_block("in_window_curtains_large")
	wb._update_ghost_from_mouse(back_wall_sp, false, false)
	var yaw_before: float = wb.ghost_effective_rot_y
	wb.handle_workbench_input(_key_event(KEY_R))
	check(is_equal_approx(wb.ghost_effective_rot_y, yaw_before) and is_equal_approx(wb.active_rot_y, 0.0), "KEY_R does not rotate wall-only ghost")
	wb.handle_workbench_input(_wheel_event(back_wall_sp, true))
	check(is_equal_approx(wb.ghost_effective_rot_y, yaw_before) and is_equal_approx(wb.active_rot_y, 0.0), "mouse wheel does not rotate wall-only ghost")

	# Inspect an existing wall-mounted window in scene 02
	var win_uid := ""
	var floor_uid := ""
	for rec in loader.spawned_records:
		var bid_r := String((rec.data as Dictionary).get("id", ""))
		if win_uid.is_empty() and catalog.is_wall_mounted(bid_r):
			win_uid = String((rec.data as Dictionary).get("inst_uid", ""))
		elif floor_uid.is_empty() and not catalog.is_wall_mounted(bid_r) and catalog.get_mount_mode(bid_r) == "ground":
			floor_uid = String((rec.data as Dictionary).get("inst_uid", ""))
	check(not win_uid.is_empty() and not floor_uid.is_empty(), "found both wall and ground items in scene 02")

	var win_rec: Dictionary = loader.find_record_by_uid(win_uid)
	var win_node: Node3D = win_rec.node
	var win_orig_pos: Vector3 = win_node.position
	var win_orig_rot: float = float(win_rec.data.rot_y)

	wb.set_grab_mode(true)
	wb.select_inspected_target("asset", win_uid)
	await process_frame
	var wall_pill_btns := _pill_button_texts(wb)
	check(not ("↻45°" in wall_pill_btns) and not ("↻90°" in wall_pill_btns), "wall-mounted context pill hides ↻45°/↻90° buttons")
	check("⇄镜像" in wall_pill_btns and "⊕克隆" in wall_pill_btns, "wall-mounted context pill keeps mirror and clone")
	check("仅墙挂" in wb.context_badge_lbl.text, "wall-mounted context pill badge states 仅墙挂")

	wb.handle_workbench_input(_key_event(KEY_R))
	check(is_equal_approx(win_node.rotation_degrees.y, win_orig_rot), "KEY_R does not rotate inspected wall item")
	var rot_tr: Dictionary = wb.execute_nondestructive_transform(win_uid, win_orig_pos, win_orig_rot + 45.0, false, true)
	check(not bool(rot_tr.get("ok", false)) and String(rot_tr.get("reason", "")) == "wall_mount_auto_oriented", "execute_nondestructive_transform blocks in-place wall rotation")

	# Test wall-aligned clone keeps exact same wall plane (no floating off wall)
	var count_before_clone := loader.spawned_records.size()
	for child in wb.context_actions_box.get_children():
		if child is Button and (child as Button).text == "⊕克隆":
			(child as Button).pressed.emit()
			break
	await process_frame
	check(loader.spawned_records.size() == count_before_clone + 1, "wall item cloned")
	var cloned_rec: Dictionary = loader.spawned_records[loader.spawned_records.size() - 1]
	var cloned_pos: Vector3 = (cloned_rec.node as Node3D).position
	if is_equal_approx(win_orig_rot, 0.0):
		check(absf(cloned_pos.z - win_orig_pos.z) < 0.02 and absf(cloned_pos.x - win_orig_pos.x) > 0.5, "back-wall clone stays flush on wall Z")
	wb.perform_undo()
	await process_frame

	# Drag wall item off wall -> commit reverts to original wall position
	check(wb._begin_grab_on_node(win_node, false), "begin grab on wall item")
	wb.handle_workbench_input(_key_event(KEY_R))
	check(is_equal_approx(wb.grab_rot_y, win_orig_rot), "KEY_R ignored during wall drag")
	wb._update_active_grab_from_mouse(floor_sp, false, false)
	check(not wb.grab_can_commit and wb.grab_invalid_reason == "wall_required", "dragging wall item onto floor marks wall_required")
	wb._commit_or_revert_active_grab()
	check(win_node.position.distance_to(win_orig_pos) < 0.01, "releasing wall item off wall reverts to original wall position")

	# Floor item STILL rotates normally in build mode & context pill
	wb.set_grab_mode(false)
	wb._select_category(_find_cat_idx(catalog, "indoor_furniture"))
	wb._select_block("in_armchair_coral")
	await process_frame
	wb.active_rot_y = 0.0
	wb.handle_workbench_input(_key_event(KEY_R))
	check(is_equal_approx(wb.active_rot_y, 45.0), "KEY_R still rotates floor furniture +45 deg")
	wb.set_grab_mode(true)
	wb.select_inspected_target("asset", floor_uid)
	await process_frame
	var floor_pill_btns := _pill_button_texts(wb)
	check("↻45°" in floor_pill_btns and "↻90°" in floor_pill_btns, "floor context pill keeps ↻45° and ↻90° buttons")

	# --- 5. Outdoor wall snap & ground rejection (Scene 07) ---
	wb.set_workbench_open(false)
	game.load_standalone_scene(6) # 07 waterfall valley
	await physics_frame
	await physics_frame
	await process_frame
	wb.set_workbench_open(true)
	wb._select_category(wall_cat_idx)
	wb._select_block("window_shutters_flowerbox")
	await process_frame

	var grass_sp: Vector2 = wb._world_to_screen(Vector3(-4.0, 0.0, 4.5))
	var res_grass: Dictionary = wb._compute_smart_placement(grass_sp, "window_shutters_flowerbox", false, 90.0, 0.0, false, true, empty_rids)
	check(not bool(res_grass.can_commit) and String(res_grass.invalid_reason) == "wall_required", "outdoor grass rejects wall window even with Alt")

	var cottage_wall_sp: Vector2 = wb._world_to_screen(Vector3(5.15, 3.6, -3.9))
	var res_cottage: Dictionary = wb._compute_smart_placement(cottage_wall_sp, "window_shutters_flowerbox", false, 90.0, 0.0, false, false, empty_rids)
	check(bool(res_cottage.wall_mounted) and String(res_cottage.attached_bldg) == "bldg_cliff_cottage", "outdoor window snaps onto cliff cottage wall")
	check(is_equal_approx(float(res_cottage.rot_y), 0.0), "outdoor front wall auto-orients rot_y=0")

	# --- 6. RPC metadata exposes wall_only / rotatable ---
	var bp_list: Dictionary = game.rpc_daemon._execute_method({}, "blueprint.list", {})
	var found_wall_bp := false
	for bp in bp_list.get("blueprints", []):
		if String(bp.get("id", "")) == "ugc_indoor_daylight_window":
			found_wall_bp = true
			check(bool(bp.get("wall_only", false)) and not bool(bp.get("rotatable", true)), "blueprint.list reports wall_only=true, rotatable=false for wall UGC")
	check(found_wall_bp, "ugc_indoor_daylight_window present in blueprint.list")

	var snap: Dictionary = game.rpc_daemon._execute_method({}, "world.get_snapshot", {})
	var found_wall_snap := false
	for a in snap.get("assets", []):
		if String(a.get("block_id", "")) == "window_shutters_flowerbox":
			found_wall_snap = true
			check(String(a.get("mount", "")) == "wall" and not bool(a.get("rotatable", true)), "world.get_snapshot reports mount=wall, rotatable=false")
			break
	check(found_wall_snap, "window_shutters_flowerbox present in snapshot")

	# --- 7. Drawer search & placement state synchronization ---
	var indoor_cat_idx := _find_cat_idx(catalog, "indoor_furniture")
	wb._select_category(indoor_cat_idx)
	wb._select_block("in_armchair_coral")
	await process_frame
	wb.set_drawer_search_filter("椅")
	check(wb.drawer_items_box.get_child_count() == 4 and wb.active_cat_badge_lbl.text.ends_with("4"), "chair search count updates synchronously without stale cards")
	check(wb._drawer_has_selection and wb.ghost_root.visible, "matching active chair stays selected with visible ghost")

	wb.set_drawer_search_filter("百叶花箱")
	check(not wb._drawer_has_selection and not wb.ghost_root.visible, "unmatched search hides ghost")
	var count_before_unselected := loader.spawned_records.size()
	wb.ghost_can_commit = true
	wb.ghost_invalid_reason = ""
	wb._place_current_ghost(false)
	check(loader.spawned_records.size() == count_before_unselected, "placement blocked while search has no selected result")

	wb.search_input.grab_focus()
	await process_frame
	wb.search_input.text_submitted.emit("百叶花箱")
	await process_frame
	check(not wb.search_input.has_focus() and wb._drawer_has_selection and wb.active_block_id == "window_shutters_flowerbox" and catalog.is_wall_mounted(wb.active_block_id), "Enter selects first search hit and releases focus")
	check(wb.ghost_root.visible, "selected search hit restores ghost")
	var picked_from_search := wb.active_block_id
	wb.handle_workbench_input(_key_event(KEY_ESCAPE))
	await process_frame
	check(wb.is_open and wb.drawer_search_query.is_empty() and wb.active_block_id == picked_from_search and wb.active_cat_idx == wall_cat_idx, "Esc clears search while keeping picked item and synced category")

	wb.set_drawer_search_filter("不存在的家具xyz")
	check(not wb._drawer_has_selection and not wb.ghost_root.visible, "empty search hides ghost")
	wb.ghost_can_commit = true
	wb.ghost_invalid_reason = ""
	wb._place_current_ghost(false)
	check(loader.spawned_records.size() == count_before_unselected, "placement blocked on empty search")
	wb.set_drawer_search_filter("")

	check(loader.spawned_records.size() >= 0 and count_before_bad_place >= 0, "sanity")
	print("WORKBENCH_WALL_EXIT_CHECK %d checks, %d failures" % [checks, failures])
	quit(1 if failures else 0)
