extends SceneTree
## Godot --headless --audio-driver Dummy --fixed-fps 30 --path valley/godot --script res://tools/formal_start_check.gd -- --volatile-world
## 任务 2 回归：独立的正式开局、正式/开发地图分流、单居民跨室内外身份、空手帐去预制对白、旧开发存档与损坏存档保护。

const Store = preload("res://scripts/valley_world_store.gd")

const STARTER_ISLAND := "res://starter_world/01_starter_island.json"
const STARTER_COTTAGE := "res://starter_world/02_starter_cottage.json"

var checks := 0
var failures := 0
var _temp_slots: Array[String] = []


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


func _push_key(keycode: int) -> void:
	for down in [true, false]:
		var ev := InputEventKey.new()
		ev.keycode = keycode
		ev.pressed = down
		root.push_input(ev, true)
	await _frames(3)


func _click_control(ctrl: Control) -> void:
	var pt := ctrl.get_global_rect().get_center()
	var motion := InputEventMouseMotion.new()
	motion.position = pt
	root.push_input(motion, true)
	for down in [true, false]:
		var mouse := InputEventMouseButton.new()
		mouse.position = pt
		mouse.button_index = MOUSE_BUTTON_LEFT
		mouse.pressed = down
		root.push_input(mouse, true)
	await _frames(3)


func _push_world_left_click(game, world_pos: Vector3) -> void:
	var vp_pt: Vector2 = game.pixel_cam.unproject_position(world_pos)
	var screen_pt: Vector2 = game.sub_vp_to_screen(vp_pt)
	var motion := InputEventMouseMotion.new()
	motion.position = screen_pt
	root.push_input(motion, true)
	for down in [true, false]:
		var mouse := InputEventMouseButton.new()
		mouse.position = screen_pt
		mouse.button_index = MOUSE_BUTTON_LEFT
		mouse.pressed = down
		root.push_input(mouse, true)
	await _frames(4)


func _is_formal_world(game) -> bool:
	return bool(game.call("is_formal_world")) if game.has_method("is_formal_world") else false


func _make_temp_slot(tag: String) -> String:
	var s := "qa_formal_%s_%d_%d" % [tag, OS.get_process_id(), Time.get_ticks_usec()]
	_temp_slots.append(s)
	return s


func _cleanup_temp_slots() -> void:
	for slot in _temp_slots:
		var base_dir := "user://worlds/" + slot
		var abs_dir := ProjectSettings.globalize_path(base_dir)
		for fn in ["world.json", "world.json.bak", "world.json.tmp", "world.json.bak.tmp"]:
			var fp := abs_dir.path_join(fn)
			if FileAccess.file_exists(fp):
				DirAccess.remove_absolute(fp)
		if DirAccess.dir_exists_absolute(abs_dir):
			DirAccess.remove_absolute(abs_dir)
	_temp_slots.clear()


func _spawn_game(slot_override: String = "") -> Control:
	var game = load("res://scenes/main.tscn").instantiate()
	if not slot_override.is_empty():
		game.set("startup_world_slot_override", slot_override)
	root.add_child(game)
	game.autonomy_director.set_enabled(false)
	return game


func _free_game(game: Node) -> void:
	if game != null and is_instance_valid(game):
		game.queue_free()


func _has_demo_path(path_s: String) -> bool:
	if path_s.begins_with("res://scenes_data/"):
		return true
	if path_s.begins_with("interior://") and not path_s.begins_with("interior://starter_"):
		return true
	return false


func _run() -> void:
	root.size = Vector2i(1320, 828)

	# -------------------------------------------------------------------------
	# 1. Brand-new volatile formal start: starter island, 1 resident, empty diary
	# -------------------------------------------------------------------------
	var g := _spawn_game()
	await _frames(8)
	await physics_frame
	await physics_frame
	var loader: ValleySceneLoader = g.scene_loader
	var hud: ValleyPocketHud = g.pocket_hud

	_check(loader.current_scene_path == STARTER_ISLAND, "fresh start loads formal starter island")
	_check(_is_formal_world(g), "fresh start enters formal world mode")
	_check(loader.resident_actors.size() == 1, "starter island has exactly 1 resident")
	var clover: ValleyResidentActor = loader.resident_actors[0] if loader.resident_actors.size() >= 1 else null
	_check(clover != null and clover.char_id == "clover", "starter resident identity is clover")
	_check(clover != null and clover.is_seated_or_seating(), "starter resident seated on yard bench")

	var yard_table: Dictionary = loader.find_record_by_uid("starter_yard_table_01")
	var yard_chair: Dictionary = loader.find_record_by_uid("starter_yard_chair_01")
	var yard_bench: Dictionary = loader.find_record_by_uid("starter_yard_bench_01")
	_check(not yard_table.is_empty() and bool(loader.catalog.get_block(String(yard_table.data.id)).get("is_surface_host", false)), "starter island has usable surface table")
	_check(not yard_chair.is_empty() and not yard_bench.is_empty(), "starter island has usable bench and chair")
	_check(hud.diary_entries.is_empty(), "formal start begins with empty diary")

	# -------------------------------------------------------------------------
	# 2. No canned greeting chatter or pre-written social encounter text
	# -------------------------------------------------------------------------
	hud.set_resident_card_open(true, clover)
	await _frames(6)
	await _click_control(hud.btn_res_chat)
	var b_info: Dictionary = clover.active_bubble_info
	var b_text: String = String(b_info.get("full_text", b_info.get("text", ""))).strip_edges()
	var b_emote: String = String(b_info.get("emote", "")).strip_edges()
	_check(not b_emote.is_empty() and b_text.is_empty(), "greet button uses icon-only bubble with no canned line")
	_check(hud.diary_entries.is_empty(), "greet button does not write fake diary line")
	hud.set_resident_card_open(false)
	await _frames(4)

	# Social greeting pair check (spawn temporary second actor in volatile memory only)
	var tmp_res := loader.spawn_or_replace_resident("marina", Vector3(1.5, 0.0, 2.2), g.cam_pitch_deg, g.cam_yaw_deg, "")
	_check(bool(tmp_res.get("ok", false)), "spawn temp second actor for social pair check")
	var marina: ValleyResidentActor = g.rpc_daemon._find_resident("marina")
	if marina != null and clover != null:
		g.autonomy_director._execute_social_greeting_pair(clover, marina)
		var ta := String(clover.active_bubble_info.get("full_text", clover.active_bubble_info.get("text", ""))).strip_edges()
		var tb := String(marina.active_bubble_info.get("full_text", marina.active_bubble_info.get("text", ""))).strip_edges()
		var ea := String(clover.active_bubble_info.get("emote", "")).strip_edges()
		var eb := String(marina.active_bubble_info.get("emote", "")).strip_edges()
		_check(not ea.is_empty() and not eb.is_empty() and ta.is_empty() and tb.is_empty(), "social encounter uses icon-only bubbles with zero canned dialogue")
		# Remove temp actor cleanly before continuing
		loader.resident_actors.erase(marina)
		marina.queue_free()
		await _frames(3)
	hud.diary_entries.clear()

	# -------------------------------------------------------------------------
	# 3. Map modal, FloorplanCanvas, Workbench picker & Visit modal have zero demo entries
	# -------------------------------------------------------------------------
	hud.open_modal("map")
	await _frames(6)
	var map_paths: Array[String] = []
	var map_has_demo := false
	for rb in hud.floorplan_canvas.room_boxes:
		var rp := String(rb.get("path", ""))
		map_paths.append(rp)
		if _has_demo_path(rp):
			map_has_demo = true
	var nav_titles: Array[String] = []
	var nav_buttons: Array[Button] = []
	for ch in hud.map_nav_vbox.get_children():
		if ch is Button:
			var t_v: Variant = ch.get("title_str")
			if t_v is String:
				nav_titles.append(String(t_v))
				nav_buttons.append(ch as Button)
	_check(not map_has_demo, "formal outdoor floorplan has zero demo scene paths")
	_check(map_paths.has(STARTER_ISLAND), "formal outdoor floorplan includes starter island")
	_check(nav_titles.size() == 2, "formal map directory only lists island and starter cottage: " + str(nav_titles))
	if nav_buttons.size() >= 2:
		await _click_control(nav_buttons[1])
		var cottage_paths: Array[String] = []
		var cottage_demo := false
		for rb2 in hud.floorplan_canvas.room_boxes:
			var rp2 := String(rb2.get("path", ""))
			cottage_paths.append(rp2)
			if _has_demo_path(rp2):
				cottage_demo = true
		_check(not cottage_demo and cottage_paths.has(STARTER_COTTAGE) and cottage_paths.has(STARTER_ISLAND), "formal cottage floorplan links only cottage and island")
	hud.open_modal("")
	await _frames(4)

	# Workbench scene picker check
	g.workbench.set_workbench_open(true)
	await _frames(4)
	var wb_picker_titles: Array[String] = []
	for ch_w in g.workbench.scene_btns_box.get_children():
		if ch_w is MenuButton:
			var pop: PopupMenu = (ch_w as MenuButton).get_popup()
			for pi in range(pop.item_count):
				wb_picker_titles.append(pop.get_item_text(pi))
	_check(wb_picker_titles.size() == 2, "workbench formal scene picker only lists formal scenes: " + str(wb_picker_titles))
	var wb_has_demo := false
	for wt in wb_picker_titles:
		if "瀑布" in wt or "沙城" in wt or "甜品" in wt or "市集" in wt:
			wb_has_demo = true
	_check(not wb_has_demo, "workbench scene picker contains zero demo scenes")
	g.workbench.set_workbench_open(false)
	await _frames(4)

	# Visit modal check (no demo scene fallback card)
	hud.open_modal("visit")
	await _frames(4)
	var visit_has_demo_patisserie := false
	for vc in hud.visit_cards_hbox.get_children():
		for desc_n in vc.find_children("*", "Label", true, false):
			if "薰衣草甜品店" in (desc_n as Label).text:
				visit_has_demo_patisserie = true
	_check(not visit_has_demo_patisserie, "visit modal omits demo patisserie fallback card in formal mode")
	hud.open_modal("")
	await _frames(4)

	# -------------------------------------------------------------------------
	# 4. Number / F1 dev scene shortcuts do nothing in formal mode
	# -------------------------------------------------------------------------
	for kc in [KEY_1, KEY_2, KEY_7, KEY_0, KEY_F1]:
		await _push_key(kc)
	_check(loader.current_scene_path == STARTER_ISLAND, "dev scene number/F1 shortcuts blocked in formal mode")

	# -------------------------------------------------------------------------
	# 5. Enter cottage via real door click, check furniture & zero duplicate resident, exit back
	# -------------------------------------------------------------------------
	var door_rec: Dictionary = loader.find_record_by_uid("door_oak_entry_01")
	_check(not door_rec.is_empty() and String(door_rec.data.get("portal_to", "")) == STARTER_COTTAGE, "starter island door points to starter cottage")
	if not door_rec.is_empty():
		var door_shape: CollisionShape3D = door_rec.node.find_children("*", "CollisionShape3D", true, false)[0]
		await _push_world_left_click(g, door_shape.global_position)
		await physics_frame
		await physics_frame
	_check(loader.current_scene_path == STARTER_COTTAGE, "clicking cottage door enters starter cottage")
	_check(loader.is_indoor_scene and String(loader.room_spec.get("exit_portal_to", "")) == STARTER_ISLAND, "starter cottage exit points back to starter island")
	_check(loader.resident_actors.size() == 0, "entering cottage does not duplicate outdoor resident")
	var desk_rec: Dictionary = loader.find_record_by_uid("cottage_reading_desk")
	var chair_rec: Dictionary = loader.find_record_by_uid("cottage_desk_chair")
	var armchair_rec: Dictionary = loader.find_record_by_uid("cottage_window_armchair")
	_check(not desk_rec.is_empty() and bool(loader.catalog.get_block(String(desk_rec.data.id)).get("is_surface_host", false)), "cottage has usable reading desk surface host")
	_check(not chair_rec.is_empty() and not armchair_rec.is_empty(), "cottage has usable reading chairs")

	# Exit cottage via exit mat click
	var mat_pos := Vector3(0.0, 0.2, RoomShellBuilder.front_z(loader.room_spec) - 0.55)
	await _push_world_left_click(g, mat_pos)
	await physics_frame
	await physics_frame
	_check(loader.current_scene_path == STARTER_ISLAND, "clicking exit mat returns to starter island")
	_check(loader.resident_actors.size() == 1 and loader.resident_actors[0].char_id == "clover", "returning to island preserves single clover resident")

	_free_game(g)
	await _frames(4)

	# -------------------------------------------------------------------------
	# 6. Persistent formal slot: enter cottage, transfer resident, save, reload -> still 1 resident
	# -------------------------------------------------------------------------
	var formal_slot := _make_temp_slot("persist")
	var g1 := _spawn_game(formal_slot)
	await _frames(8)
	await physics_frame
	_check(g1.scene_loader.current_scene_path == STARTER_ISLAND and g1.world_session.store != null, "new persistent slot opens on starter island")
	_check(g1.pocket_hud.diary_entries.is_empty(), "new persistent slot starts with empty diary")
	# Move clover through the door into the cottage and save inside cottage
	var nav_res: Dictionary = g1.rpc_daemon._execute_method({}, "resident.navigate_to", {
		"char_id": "clover",
		"target_scene": STARTER_COTTAGE,
		"target_pos": [0.0, 0.0, 0.4],
		"speed_m_s": 12.0
	})
	_check(bool(nav_res.get("ok", false)), "clover can navigate from starter island into starter cottage")
	var reached := false
	for _step in range(180):
		await physics_frame
		await process_frame
		if g1.scene_loader.current_scene_path == STARTER_COTTAGE and g1.scene_loader.resident_actors.size() == 1:
			reached = true
			break
	_check(reached, "clover crosses cottage door and arrives inside cottage")
	var save1: Dictionary = g1.save_world()
	_check(bool(save1.get("ok", false)), "save formal world inside cottage succeeds")
	_free_game(g1)
	await _frames(5)

	# Restart from same slot
	var g2 := _spawn_game(formal_slot)
	await _frames(8)
	await physics_frame
	_check(g2.scene_loader.current_scene_path == STARTER_COTTAGE, "restart restores saved cottage location")
	_check(_is_formal_world(g2), "restart stays in formal world mode")
	_check(g2.scene_loader.resident_actors.size() == 1 and g2.scene_loader.resident_actors[0].char_id == "clover", "restart preserves single clover inside cottage")
	_check(g2.pocket_hud.diary_entries.is_empty(), "restart preserves empty diary with zero sample entries")
	_check(g2.load_scene_by_path(STARTER_ISLAND), "exit from restored cottage to starter island")
	await _frames(4)
	_check(g2.scene_loader.resident_actors.size() == 0, "island has 0 residents while clover lives in cottage (total=1)")
	_check(g2.load_scene_by_path(STARTER_COTTAGE), "re-enter cottage from island")
	await _frames(4)
	_check(g2.scene_loader.resident_actors.size() == 1 and g2.scene_loader.resident_actors[0].char_id == "clover", "re-entering cottage still has single clover")
	_free_game(g2)
	await _frames(5)

	# -------------------------------------------------------------------------
	# 7. Old dev save loads intact without being overwritten by formal start
	# -------------------------------------------------------------------------
	var dev_slot := _make_temp_slot("old_dev")
	var dev_store := Store.new("user://worlds/" + dev_slot)
	var parlor_path := "res://scenes_data/02_indoor_parlor_kitchen.json"
	var parlor_data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(parlor_path))
	var legacy_world := {
		"active_scene": parlor_path,
		"solar_hour": 16.5,
		"scenes": {parlor_path: parlor_data},
		"residents": {},
		"settlements": {}
	}
	var wrote_legacy := dev_store.save_world(legacy_world)
	_check(bool(wrote_legacy.get("ok", false)), "seed legacy dev save without world_mode")

	var g_dev := _spawn_game(dev_slot)
	await _frames(8)
	_check(g_dev.scene_loader.current_scene_path == parlor_path, "old dev save restores saved dev scene")
	_check(not _is_formal_world(g_dev), "old dev save stays in dev mode")
	_check(absf(float(g_dev.solar_hour) - 16.5) < 0.01, "old dev save restores solar hour")
	var persisted_dev: Dictionary = dev_store.load_world()
	var persisted_world: Dictionary = persisted_dev.get("world", {}) if persisted_dev.get("world") is Dictionary else {}
	_check(bool(persisted_dev.get("ok", false)), "opening old dev save keeps readable persisted file")
	_check(String(persisted_world.get("active_scene", "")) == parlor_path, "opening old dev save does not overwrite active_scene with formal start")
	_check(String(persisted_world.get("world_mode", "dev")) != "formal", "opening old dev save does not switch persisted world_mode to formal")
	_check(absf(float(persisted_world.get("solar_hour", -1.0)) - 16.5) < 0.01, "opening old dev save preserves persisted solar_hour")
	_check(int(persisted_world.get("world_epoch", 0)) == 2, "opening old dev save persists incremented world_epoch=2 for replay guard")
	_check(g_dev.load_standalone_scene(6) and g_dev.scene_loader.current_scene_path == String(ValleyWorldTopology.BUILTIN_SCENES[6]["path"]), "dev tool load_standalone_scene(6) keeps original index")
	_free_game(g_dev)
	await _frames(5)

	# -------------------------------------------------------------------------
	# 8. Corrupted save falls back safely to volatile formal start and never overwrites file
	# -------------------------------------------------------------------------
	var corrupt_slot := _make_temp_slot("corrupt")
	var corrupt_dir := ProjectSettings.globalize_path("user://worlds/" + corrupt_slot)
	DirAccess.make_dir_recursive_absolute(corrupt_dir)
	var corrupt_file := corrupt_dir.path_join("world.json")
	var corrupt_bytes := "{\"corrupted\": ".to_utf8_buffer()
	var cf := FileAccess.open(corrupt_file, FileAccess.WRITE)
	cf.store_buffer(corrupt_bytes)
	cf.close()

	var g_bad := _spawn_game(corrupt_slot)
	await _frames(8)
	_check(not String(g_bad.world_session.load_error).is_empty(), "corrupted save reports load_error")
	_check(g_bad.world_session.store == null, "corrupted save fallback detaches disk store")
	_check(g_bad.scene_loader.current_scene_path == STARTER_ISLAND and _is_formal_world(g_bad), "corrupted save falls back to volatile formal starter island")
	var bad_save_try: Dictionary = g_bad.save_world()
	_check(not bool(bad_save_try.get("ok", false)), "corrupted save fallback refuses to write")
	var after_bytes := FileAccess.get_file_as_bytes(corrupt_file)
	_check(after_bytes == corrupt_bytes, "corrupted save bytes on disk remain untouched")
	_free_game(g_bad)
	await _frames(4)

	_cleanup_temp_slots()
	print("FORMAL_START checks=", checks, " failures=", failures)
	quit(1 if failures else 0)
