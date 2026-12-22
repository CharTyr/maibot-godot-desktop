extends SceneTree
## Godot --headless --audio-driver Dummy --path valley/godot --script res://tools/pocket_hud_check.gd -- --volatile-world

const PetState = preload("res://scripts/valley_pet_state.gd")

var checks := 0
var failures := 0
var hud: ValleyPocketHud


func _initialize() -> void:
	if not OS.get_cmdline_user_args().has("--volatile-world"):
		print("Run with -- --volatile-world")
		quit(1)
		return
	call_deferred("_run")


func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		print("FAIL ", label)


func _click(control: Control) -> void:
	var point := control.get_global_rect().get_center()
	var motion := InputEventMouseMotion.new()
	motion.position = point
	root.push_input(motion, true)
	for down in [true, false]:
		var mouse := InputEventMouseButton.new()
		mouse.position = point
		mouse.button_index = MOUSE_BUTTON_LEFT
		mouse.pressed = down
		root.push_input(mouse, true)
	for i in 3:
		await process_frame


func _escape() -> void:
	for down in [true, false]:
		var key := InputEventKey.new()
		key.keycode = KEY_ESCAPE
		key.pressed = down
		root.push_input(key, true)
	await create_timer(0.25).timeout


func _check_formal_consumer_hud(game) -> void:
	_check(hud.res_tab_btns.size() == 4, "resident card has 4 tabs (手帐/私聊/同住/口袋)")
	_check(hud.top_left_shell.get_child(0).get_child_count() == 3 and not hud._guest_title_lbl.visible, "formal top bar omits room name pill")

	# Formal resident card: Tab 2 (同住) lists present clover + uninvited invite buttons in res_roster_grid
	await _click(hud.btn_residents)
	await create_timer(0.25).timeout
	_check(hud.is_resident_card_open and hud.btn_residents.tone == "mint", "open formal resident card")
	await _click(hud.res_tab_btns[2])
	await create_timer(0.18).timeout
	_check(hud.active_res_tab == 2 and hud.res_friends_vbox.get_child_count() >= 1, "formal 同住 tab shows present resident")
	_check(hud.res_roster_grid.get_child_count() >= 1 and String((hud.res_roster_grid.get_child(0) as Button).text) != "", "formal 同住 roster includes invite names")
	await _escape()
	_check(not hud.is_resident_card_open, "close formal resident card")

	# Backpack & Encyclopedia modals open and close cleanly from bottom dock
	await _click(hud.btn_dock_bag)
	await create_timer(0.24).timeout
	_check(hud.active_modal == "backpack" and hud.backpack_modal.visible, "open backpack modal from dock")
	await _escape()
	_check(hud.active_modal.is_empty(), "close backpack modal")

	await _click(hud.btn_dock_encyclopedia)
	await create_timer(0.24).timeout
	_check(hud.active_modal == "encyclopedia" and hud.encyclopedia_modal.visible, "open encyclopedia modal from dock")
	await _escape()
	_check(hud.active_modal.is_empty(), "close encyclopedia modal")

	# Formal workbench opens in light consumer owned-decor mode (dark dev bar hidden)
	await _click(hud.btn_dock_build)
	await create_timer(0.12).timeout
	_check(
		game.workbench.is_open
		and game.workbench.is_formal_decor_mode
		and game.workbench.formal_decor_root != null
		and game.workbench.formal_decor_root.visible
		and not game.workbench.top_bar.visible
		and not hud.bottom_dock_shell.visible,
		"formal dock build enters light owned-decor workbench"
	)
	game.workbench.set_workbench_open(false)
	await create_timer(0.12).timeout
	_check(not game.workbench.is_open and hud.bottom_dock_shell.visible, "exit formal workbench restores dock")


func _check_residents() -> void:
	await _click(hud.btn_residents)
	await create_timer(0.25).timeout
	_check(hud.is_resident_card_open and hud.btn_residents.tone == "mint", "open resident card")
	await _click(hud.res_tab_btns[2])
	await create_timer(0.20).timeout
	var cid := hud.scene_loader.resident_actors[1].char_id
	var row := hud.res_friends_vbox.get_child(1)
	hud._refresh_resident_card_contents()
	_check(hud.res_friends_vbox.get_child(1) == row, "activity refresh preserves row")
	_check(String((row as Button).text) != "", "present resident row includes name")
	await _click(hud.res_friends_vbox.get_child(1))
	_check(hud.selected_resident_id == cid and hud.top_right_portrait_btn.tone == "mint", "focus whole row")
	await _click(hud.btn_res_maker)
	await create_timer(0.24).timeout
	_check(hud.active_modal == "maker" and hud.studio.source_id == cid, "edit selected partner")
	hud.studio._open_custom_color("hair")
	await create_timer(0.05).timeout
	await _escape()
	_check(hud.active_modal == "maker" and not hud.studio._color_picker.is_open, "picker returns to studio")
	await _escape()
	_check(hud.is_resident_card_open and hud.active_res_tab == 2 and hud.selected_resident_id == cid, "studio returns to same tab and partner")
	var pet_actor := hud._resolve_active_resident()
	hud.pet_presenter.wait_for_reply(pet_actor)
	_check(
		hud.pet_presenter.machine.state == PetState.State.THINKING
		and pet_actor.pet_presentation_state == PetState.State.THINKING,
		"chat wait drives the selected resident's thinking presentation"
	)
	hud._on_runtime_private_chat_changed(cid, {"sender": "resident", "text": "动作测试"}, 0)
	_check(
		hud.pet_presenter.machine.state == PetState.State.TALKING
		and String(pet_actor.active_bubble_info.get("full_text", "")) == "动作测试",
		"resident chat signal drives talking motion and world dialogue"
	)
	hud.pet_presenter.tick(5.1)
	await create_timer(0.30).timeout
	_check(
		hud.pet_presenter.machine.state == PetState.State.IDLE
		and pet_actor.pet_presentation_state == PetState.State.IDLE,
		"finished reply returns the resident to neutral presentation"
	)
	await _escape()
	_check(not hud.is_resident_card_open and hud.btn_residents.tone == "normal", "close card")


func _check_map() -> void:
	var start := hud.scene_loader.current_scene_path
	await _click(hud.btn_dock_map)
	await create_timer(0.26).timeout
	_check(hud.active_modal == "map" and hud.map_sub_tab == "island" and not hud.btn_map_locate.visible, "map opens at current location on island tab")
	await _click(hud.map_nav_vbox.get_child(2))
	_check(hud.btn_map_locate.visible and hud.btn_map_enter.visible and hud.scene_loader.current_scene_path == start, "inspect another home")
	await _click(hud.btn_map_locate)
	_check(hud.selected_map_home_key == "__outdoor__" and not hud.btn_map_enter.visible, "locate current scene")
	await _click(hud.map_nav_vbox.get_child(3))
	var destination := ValleyWorldTopology.home_path(hud.selected_map_home_key)
	await _click(hud.btn_map_enter)
	await create_timer(0.34).timeout
	_check(hud.active_modal.is_empty() and hud.scene_loader.current_scene_path == destination, "travel to building")
	_check(hud.top_left_shell.get_child(0).get_child_count() == 3 and not hud._guest_title_lbl.visible, "top bar omits room name pill")
	await _click(hud.btn_dock_map)
	await create_timer(0.25).timeout
	_check(hud.active_modal == "map" and not hud.btn_map_enter.visible, "map button opens map at destination")
	await _escape()


func _check_visit() -> void:
	# Visit tickets live inside the Map modal's [本岛 | 串门] sub-tab
	await _click(hud.btn_dock_map)
	await create_timer(0.26).timeout
	await _click(hud._map_tab_visit_btn)
	await create_timer(0.12).timeout
	_check(hud.active_modal == "map" and hud.map_sub_tab == "visit" and hud._map_visit_body.visible, "open visit sub-tab in map")
	hud._import_ticket("invalid")
	_check(hud.active_modal == "map" and hud.map_sub_tab == "visit" and not hud._visit_stub.feedback.text.is_empty(), "invalid ticket feedback")
	# 用临时节点模拟溢出的车票。
	_check(hud.visit_cards_hbox.get_child_count() > 0, "visit cards populated")
	if hud.visit_cards_hbox.get_child_count() > 0:
		var extra := Control.new()
		extra.custom_minimum_size = (hud.visit_cards_hbox.get_child(0) as Control).custom_minimum_size
		hud.visit_cards_hbox.add_child(extra)
		await create_timer(0.05).timeout
		var fixed := hud.btn_visit_share.get_global_rect()
		_check(hud._visit_next.visible and hud._visit_prev.disabled, "page arrows for overflow")
		await _click(hud._visit_next)
		_check(hud._visit_scroll.scroll_horizontal > 0 and hud.btn_visit_share.get_global_rect() == fixed, "paging keeps ticket actions visible")
		await _click(hud._visit_prev)
		_check(hud._visit_scroll.scroll_horizontal == 0, "back to first ticket")
		await _click(hud.visit_cards_hbox.get_child(0))
		await create_timer(0.34).timeout
		_check(hud.scene_loader.current_scene_path.begins_with("guest://") and hud.guest_home_btn.visible and not hud.btn_dock_build.visible, "guest actions")
		await _click(hud.btn_dock_map)
		await create_timer(0.26).timeout
		var last := hud.map_nav_vbox.get_child(-1) as Control
		_check(hud.map_nav_vbox.get_parent().get_global_rect().encloses(last.get_global_rect()), "guest map shows last building")
		await _escape()
		await _click(hud.guest_home_btn)
		await create_timer(0.34).timeout
		_check(not hud.scene_loader.current_scene_path.begins_with("guest://") and hud.btn_dock_build.visible, "return home")


func _run() -> void:
	var game = load("res://scenes/main.tscn").instantiate()
	game.force_legacy_world = true
	root.add_child(game)
	game.autonomy_director.set_enabled(false)
	hud = game.pocket_hud
	for i in 6:
		await process_frame
	_check(game.world_session.store == null, "volatile world")
	for key in [hud.btn_dock_bag, hud.btn_dock_map, hud.btn_dock_camera, hud.btn_dock_encyclopedia, hud.btn_dock_build]:
		_check(
			key.display_label != ""
			and String(key.tone) != "coral"
			and hud.bottom_dock_shell.get_global_rect().encloses(key.get_global_rect()),
			"visible non-coral dock label: " + String(key.display_label)
		)
	await _check_formal_consumer_hud(game)

	# Switch to multi-resident outdoor scene 6 to exercise full resident switching, multi-building map, visit tickets, camera & workbench
	game.load_standalone_scene(6)
	for i in 6:
		await process_frame
	await _check_residents()
	await _check_map()
	await _check_visit()

	# Camera 远 -> 中 -> 近 zoom cycle and clean exit
	await _click(hud.btn_dock_camera)
	await create_timer(0.22).timeout
	_check(hud.is_camera_mode and hud.cam_zoom_idx == 0 and hud.btn_cam_zoom.display_label == "远", "camera opens at 远")
	await _click(hud.btn_cam_zoom)
	_check(hud.is_camera_mode and hud.cam_zoom_idx == 1 and hud.btn_cam_zoom.display_label == "中", "camera zoom 远->中")
	await _click(hud.btn_cam_zoom)
	_check(hud.is_camera_mode and hud.cam_zoom_idx == 2 and hud.btn_cam_zoom.display_label == "近", "camera zoom 中->近")
	await _click(hud.btn_cam_close)
	_check(not hud.is_camera_mode and hud.cam_zoom_idx == 0 and hud.btn_cam_zoom.display_label == "远" and hud.bottom_dock_shell.visible, "exit camera resets zoom and restores dock")

	await _click(hud.btn_dock_build)
	_check(game.workbench.is_open and not hud.bottom_dock_shell.visible, "enter workbench")
	game.queue_free()
	for i in 3:
		await process_frame
	print("POCKET_HUD checks=", checks, " failures=", failures)
	quit(1 if failures else 0)
