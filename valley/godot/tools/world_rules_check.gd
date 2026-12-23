extends SceneTree
## Mai Valley v3 · Phase 1 交互规则、信号边沿与门洞可用性专项验收
## 在隔离用户数据目录中运行:
##   HOME="$(mktemp -d)" /Applications/Godot.app/Contents/MacOS/Godot --headless --audio-driver Dummy --path valley/godot --fixed-fps 30 -s tools/world_rules_check.gd

var checks: int = 0
var failures: int = 0

var _fired_links: Array[Dictionary] = []
var _mutated_events: Array[Dictionary] = []


func _initialize() -> void:
	call_deferred("_run")


func _expect(cond: bool, label: String, detail: Variant = null) -> void:
	checks += 1
	if cond:
		print("PASS ", label)
	else:
		failures += 1
		if detail != null:
			print("FAIL ", label, " :: ", detail)
		else:
			print("FAIL ", label)


func _step(n: int = 3) -> void:
	for _i in range(n):
		await physics_frame
		await process_frame


func _on_linkage_fired(link_id: String, source_uid: String, target_uid: String, signal_name: String, action_id: String) -> void:
	_fired_links.append({
		"id": link_id,
		"source_uid": source_uid,
		"target_uid": target_uid,
		"signal": signal_name,
		"action": action_id
	})


func _on_asset_state_mutated(inst_uid: String, block_id: String, new_state: Dictionary) -> void:
	_mutated_events.append({
		"uid": inst_uid,
		"block_id": block_id,
		"state": new_state.duplicate(true)
	})


func _reset_logs() -> void:
	_fired_links.clear()
	_mutated_events.clear()


func _count_links(link_id: String = "", sig_name: String = "", source_uid: String = "", target_uid: String = "") -> int:
	var c: int = 0
	for ev in _fired_links:
		if not link_id.is_empty() and String(ev["id"]) != link_id:
			continue
		if not sig_name.is_empty() and String(ev["signal"]) != sig_name:
			continue
		if not source_uid.is_empty() and String(ev["source_uid"]) != source_uid:
			continue
		if not target_uid.is_empty() and String(ev["target_uid"]) != target_uid:
			continue
		c += 1
	return c


func _count_mutations(uid: String = "") -> int:
	var c: int = 0
	for ev in _mutated_events:
		if not uid.is_empty() and String(ev["uid"]) != uid:
			continue
		c += 1
	return c


func _make_link(lid: String, src: String, sig_name: String, tgt: String, act: String) -> Dictionary:
	return {
		"id": lid,
		"label": "%s -> %s" % [sig_name, act],
		"source_uid": src,
		"when_signal": sig_name,
		"condition": {},
		"target_uid": tgt,
		"do_action": act
	}


func _load_test_room(game: Control, blocks: Array, links: Array = [], residents: Array = []) -> void:
	var room := {
		"type": "indoor",
		"room_spec": {
			"width_m": 16.0,
			"depth_m": 10.0,
			"wall_height_m": 4.2,
			"theme": "oak_warm",
			"door_x": 0.0,
			"exit_portal_to": "res://scenes_data/01_outdoor_village.json"
		},
		"blocks": blocks,
		"asset_links": links,
		"residents_ref": residents
	}
	game.scene_loader.load_scene_from_dict(room, "user://world_rules_test_room.json", -30.0, 0.0)
	game._post_scene_loaded_sync()
	await _step(4)
	game.rebake_nav_graph_now()


func _glass_emission(rec: Dictionary) -> float:
	for entry in rec._mesh_entries:
		var mi: MeshInstance3D = entry.mi
		for i in mi.mesh.get_surface_count():
			if "glass" in mi.mesh.surface_get_material(i).resource_name:
				var mat: ShaderMaterial = mi.get_active_material(i)
				for slot in rec._mm_slots:
					if slot.mi == mi and not mi.visible:
						mat = slot.mm.mesh.surface_get_material(i)
				return float(mat.get_shader_parameter("emissive_strength"))
	return -1.0


func _run() -> void:
	print("USER_DATA_DIR ", OS.get_user_data_dir())
	var game = load("res://scenes/main.tscn").instantiate()
	game.set("force_legacy_world", true)
	root.add_child(game)
	game.autonomy_director.set_enabled(false)
	await _step(4)

	var loader: ValleySceneLoader = game.scene_loader
	var bus: ValleyCapabilityBus = loader.capability_bus
	var nav: ValleyNavGraph3D = game.nav_graph

	bus.linkage_fired.connect(_on_linkage_fired)
	bus.asset_state_mutated.connect(_on_asset_state_mutated)

	# =========================================================================
	# 1. Explicit vs Derived Signal Deduplication
	# =========================================================================
	var blocks_1: Array = [
		{"id": "in_floor_lamp", "inst_uid": "lamp_01", "pos": [-4.0, 0.0, -1.0], "rot_y": 0.0, "state": {"powered": false, "dim_level": 1.0}},
		{"id": "in_floor_lamp", "inst_uid": "lamp_default_on", "pos": [-2.5, 0.0, -1.0], "rot_y": 0.0, "state": {"powered": true, "dim_level": 1.0}},
		{"id": "in_piano_upright", "inst_uid": "piano_01", "pos": [-0.5, 0.0, -1.0], "rot_y": 0.0, "state": {"playing": false}},
		{"id": "prop_teapot_cups", "inst_uid": "teapot_01", "pos": [1.5, 0.0, -1.0], "rot_y": 0.0, "state": {"active_heat": false}},
		{"id": "in_bookcase_double", "inst_uid": "cabinet_01", "pos": [3.5, 0.0, -1.0], "rot_y": 0.0, "state": {"open": false, "stocked": false}},
		{"id": "in_planter_tall", "inst_uid": "sink_01", "pos": [5.5, 0.0, -1.0], "rot_y": 0.0}
	]
	var links_1: Array = [
		_make_link("lnk_l_on", "lamp_01", "on_power_on", "sink_01", "inspect_pulse"),
		_make_link("lnk_l_off", "lamp_01", "on_power_off", "sink_01", "inspect_pulse"),
		_make_link("lnk_l_chg", "lamp_01", "on_state_changed", "sink_01", "inspect_pulse"),
		_make_link("lnk_l_int", "lamp_01", "on_interacted", "sink_01", "inspect_pulse"),
		_make_link("lnk_ld_on", "lamp_default_on", "on_power_on", "sink_01", "inspect_pulse"),
		_make_link("lnk_p_on", "piano_01", "on_play_started", "sink_01", "inspect_pulse"),
		_make_link("lnk_p_off", "piano_01", "on_play_stopped", "sink_01", "inspect_pulse"),
		_make_link("lnk_p_chg", "piano_01", "on_state_changed", "sink_01", "inspect_pulse"),
		_make_link("lnk_t_on", "teapot_01", "on_heat_on", "sink_01", "inspect_pulse"),
		_make_link("lnk_t_off", "teapot_01", "on_heat_off", "sink_01", "inspect_pulse"),
		_make_link("lnk_c_open", "cabinet_01", "on_opened", "sink_01", "inspect_pulse"),
		_make_link("lnk_c_close", "cabinet_01", "on_closed", "sink_01", "inspect_pulse"),
		_make_link("lnk_c_chg", "cabinet_01", "on_state_changed", "sink_01", "inspect_pulse")
	]
	await _load_test_room(game, blocks_1, links_1)
	var lamp := loader.find_record_by_uid("lamp_01")
	var peer := loader.find_record_by_uid("lamp_default_on")
	game.set_solar_hour(22.0)
	_expect(_glass_emission(lamp) == 0.0 and _glass_emission(peer) > 0.0, "loaded lamps have independent emission at night")

	_reset_logs()
	_expect(bus.invoke_asset_action(loader, "lamp_01", "turn_on"), "turn_on succeeds on unlit lamp")
	await _step(16)
	loader.rebuild_multimesh_batches()
	_expect(not lamp._mm_slots.is_empty() and _glass_emission(lamp) > 0.0, "lit lamps share a luminous batch")
	_expect(_count_links("lnk_l_on") == 1 and _fired_links.size() == 1,
		"turn_on emits on_power_on exactly once (dedup explicit+derived)", _fired_links)

	_reset_logs()
	_expect(bus.invoke_asset_action(loader, "lamp_01", "turn_on"), "repeated turn_on stays ok (idempotent)")
	_expect(_fired_links.is_empty() and _count_mutations("lamp_01") == 0,
		"repeated turn_on suppresses duplicate edge & mutation", [_fired_links, _mutated_events])

	_reset_logs()
	_expect(bus.invoke_asset_action(loader, "lamp_default_on", "turn_on"), "turn_on on already-powered lamp (dim 1.0->1.35) succeeds")
	var ld_st: Dictionary = loader.find_record_by_uid("lamp_default_on").capabilities.state
	_expect(is_equal_approx(float(ld_st.get("dim_level", 0.0)), 1.35) and _count_mutations("lamp_default_on") == 1 and _count_links("lnk_ld_on") == 0,
		"already-powered turn_on updates dim_level without false on_power_on edge", [ld_st, _fired_links, _mutated_events])

	_reset_logs()
	_expect(bus.invoke_asset_action(loader, "lamp_default_on", "turn_on"), "second turn_on after dim boost is idempotent no-op")
	_expect(_fired_links.is_empty() and _count_mutations("lamp_default_on") == 0,
		"second turn_on after dim boost emits zero signals and zero mutations", [_fired_links, _mutated_events])

	_reset_logs()
	_expect(bus.invoke_asset_action(loader, "lamp_01", "turn_off"), "turn_off succeeds on lit lamp")
	_expect(_glass_emission(lamp) == 0.0 and _glass_emission(peer) > 0.0, "turn_off immediately darkens just one shade")
	await _step(16)
	game.set_solar_hour(12.0)
	_expect(_glass_emission(lamp) == 0.0 and _glass_emission(peer) > 0.0, "unlit shade survives animation, rebatching and daylight")
	loader.paint_placed_node_custom_remap(lamp.node, {"wood_oak": "wood_dark"})
	_expect(_glass_emission(lamp) == 0.0, "painting an unlit lamp preserves its power state")
	_expect(_count_links("lnk_l_off") == 1 and _fired_links.size() == 1,
		"turn_off emits on_power_off exactly once", _fired_links)

	_reset_logs()
	_expect(bus.invoke_asset_action(loader, "lamp_01", "turn_off"), "repeated turn_off stays ok")
	_expect(_fired_links.is_empty() and _count_mutations("lamp_01") == 0,
		"repeated turn_off suppresses duplicate edge", [_fired_links, _mutated_events])

	_reset_logs()
	_expect(bus.invoke_asset_action(loader, "piano_01", "start_playing"), "start_playing succeeds")
	_expect(_count_links("lnk_p_on") == 1 and _fired_links.size() == 1,
		"start_playing emits on_play_started exactly once (dedup explicit+derived)", _fired_links)

	_reset_logs()
	_expect(bus.invoke_asset_action(loader, "piano_01", "start_playing"), "repeated start_playing stays ok")
	_expect(_fired_links.is_empty() and _count_mutations("piano_01") == 0,
		"repeated start_playing suppresses duplicate edge", [_fired_links, _mutated_events])

	_reset_logs()
	_expect(bus.invoke_asset_action(loader, "piano_01", "stop_playing"), "stop_playing succeeds")
	_expect(_count_links("lnk_p_off") == 1 and _fired_links.size() == 1,
		"stop_playing emits on_play_stopped exactly once", _fired_links)

	_reset_logs()
	_expect(bus.invoke_asset_action(loader, "piano_01", "stop_playing"), "repeated stop_playing stays ok")
	_expect(_fired_links.is_empty() and _count_mutations("piano_01") == 0,
		"repeated stop_playing suppresses duplicate edge", [_fired_links, _mutated_events])

	_reset_logs()
	_expect(bus.invoke_asset_action(loader, "teapot_01", "activate_heat"), "activate_heat succeeds")
	_expect(_count_links("lnk_t_on") == 1 and _fired_links.size() == 1,
		"activate_heat emits on_heat_on exactly once", _fired_links)
	_reset_logs()
	bus.invoke_asset_action(loader, "teapot_01", "activate_heat")
	_expect(_fired_links.is_empty() and _count_mutations("teapot_01") == 0,
		"repeated activate_heat suppresses duplicate edge", _fired_links)
	_reset_logs()
	bus.invoke_asset_action(loader, "teapot_01", "deactivate_heat")
	_expect(_count_links("lnk_t_off") == 1 and _fired_links.size() == 1,
		"deactivate_heat emits on_heat_off exactly once", _fired_links)

	_reset_logs()
	bus.invoke_asset_action(loader, "cabinet_01", "toggle_open")
	_expect(_count_links("lnk_c_open") == 1 and _count_links("lnk_c_chg") == 1 and _fired_links.size() == 2,
		"toggle_open emits on_state_changed and on_opened once each", _fired_links)
	_reset_logs()
	bus.invoke_asset_action(loader, "cabinet_01", "toggle_open")
	_expect(_count_links("lnk_c_close") == 1 and _count_links("lnk_c_chg") == 1 and _fired_links.size() == 2,
		"second toggle_open emits on_state_changed and on_closed once each", _fired_links)
	_reset_logs()
	bus.invoke_asset_action(loader, "cabinet_01", "restock")
	_expect(_count_links("lnk_c_chg") == 1, "first restock emits on_state_changed once", _fired_links)
	_reset_logs()
	bus.invoke_asset_action(loader, "cabinet_01", "restock")
	_expect(_fired_links.is_empty() and _count_mutations("cabinet_01") == 0,
		"repeated restock suppresses duplicate on_state_changed", _fired_links)

	# =========================================================================
	# 2. set_state Edge Trigger & Repeated Same-State Suppression
	# =========================================================================
	_reset_logs()
	_expect(bus.invoke_asset_action(loader, "lamp_01", "set_state", {"powered": true}), "set_state powered=true succeeds")
	_expect(_count_links("lnk_l_chg") == 1 and _count_links("lnk_l_on") == 1 and _fired_links.size() == 2,
		"set_state powered false->true emits on_state_changed and on_power_on once", _fired_links)

	_reset_logs()
	_expect(bus.invoke_asset_action(loader, "lamp_01", "set_state", {"powered": true}), "repeated set_state powered=true stays ok")
	_expect(_fired_links.is_empty() and _count_mutations("lamp_01") == 0,
		"repeated set_state same value emits zero signals and zero mutations", [_fired_links, _mutated_events])

	_reset_logs()
	bus.invoke_asset_action(loader, "piano_01", "set_state", {"playing": true})
	_expect(_count_links("lnk_p_chg") == 1 and _count_links("lnk_p_on") == 1 and _fired_links.size() == 2,
		"set_state playing false->true emits on_state_changed and on_play_started once", _fired_links)
	_reset_logs()
	bus.invoke_asset_action(loader, "piano_01", "set_state", {"playing": true})
	_expect(_fired_links.is_empty() and _count_mutations("piano_01") == 0,
		"repeated set_state playing=true emits zero signals", _fired_links)

	# =========================================================================
	# 3. interact Deduplication (fallback, seat, door, switchable, idempotent primary)
	# =========================================================================
	var blocks_2: Array = [
		{"id": "in_planter_tall", "inst_uid": "prop_01", "pos": [-5.0, 0.0, 0.0], "rot_y": 0.0},
		{"id": "in_armchair_coral", "inst_uid": "seat_01", "pos": [-3.0, 0.0, 0.0], "rot_y": 0.0},
		{"id": "door_oak_entry", "inst_uid": "door_01", "pos": [-1.0, 0.0, 0.0], "rot_y": 0.0, "state": {"locked": false}},
		{"id": "in_floor_lamp", "inst_uid": "lamp_int", "pos": [1.0, 0.0, 0.0], "rot_y": 0.0, "state": {"powered": false}},
		{"id": "ugc_smoke_canister", "inst_uid": "smoke_01", "pos": [3.0, 0.0, 0.0], "rot_y": 0.0, "state": {"smoke_deployed": false}},
		{"id": "in_planter_tall", "inst_uid": "sink_02", "pos": [5.5, 0.0, 0.0], "rot_y": 0.0}
	]
	var links_2: Array = [
		_make_link("lnk_prop_int", "prop_01", "on_interacted", "sink_02", "inspect_pulse"),
		_make_link("lnk_seat_int", "seat_01", "on_interacted", "sink_02", "inspect_pulse"),
		_make_link("lnk_door_int", "door_01", "on_interacted", "sink_02", "inspect_pulse"),
		_make_link("lnk_lamp_int", "lamp_int", "on_interacted", "sink_02", "inspect_pulse"),
		_make_link("lnk_lamp_chg", "lamp_int", "on_state_changed", "sink_02", "inspect_pulse"),
		_make_link("lnk_lamp_on", "lamp_int", "on_power_on", "sink_02", "inspect_pulse"),
		_make_link("lnk_smoke_int", "smoke_01", "on_interacted", "sink_02", "inspect_pulse"),
		_make_link("lnk_smoke_chg", "smoke_01", "on_state_changed", "sink_02", "inspect_pulse")
	]
	await _load_test_room(game, blocks_2, links_2)

	_reset_logs()
	var prop_lbl: String = bus.interact_with_asset_uid(loader, "prop_01")
	_expect(not prop_lbl.is_empty() and _count_links("lnk_prop_int") == 1,
		"interact_with_asset_uid on fallback prop emits on_interacted once (not twice)", [prop_lbl, _fired_links])

	_reset_logs()
	_expect(bus.invoke_asset_action(loader, "prop_01", "interact") and _count_links("lnk_prop_int") == 1,
		"invoke_asset_action('interact') on fallback prop emits on_interacted once", _fired_links)

	_reset_logs()
	var seat_lbl: String = bus.interact_with_asset_uid(loader, "seat_01")
	_expect(not seat_lbl.is_empty() and _count_links("lnk_seat_int") == 1,
		"interact_with_asset_uid on seat (fluff_cushion) emits on_interacted once", [seat_lbl, _fired_links])

	_reset_logs()
	var door_lbl: String = bus.interact_with_asset_uid(loader, "door_01")
	var door_locked: bool = bool(loader.find_record_by_uid("door_01").capabilities.state.get("locked", false))
	_expect(not door_lbl.is_empty() and door_locked and _count_links("lnk_door_int") == 1,
		"interact_with_asset_uid on door toggles lock and emits on_interacted once", [door_lbl, door_locked, _fired_links])

	_reset_logs()
	var lamp_lbl: String = bus.interact_with_asset_uid(loader, "lamp_int")
	var lamp_on: bool = bool(loader.find_record_by_uid("lamp_int").capabilities.state.get("powered", false))
	_expect(not lamp_lbl.is_empty() and lamp_on and _count_links("lnk_lamp_int") == 1 and _count_links("lnk_lamp_chg") == 1 and _count_links("lnk_lamp_on") == 1,
		"interact on lamp fires on_state_changed, on_power_on, on_interacted once each", _fired_links)

	_reset_logs()
	bus.interact_with_asset_uid(loader, "smoke_01")
	_expect(_count_links("lnk_smoke_chg") == 1 and _count_links("lnk_smoke_int") == 1,
		"first interact on smoke canister emits on_state_changed and on_interacted once each", _fired_links)
	_reset_logs()
	bus.interact_with_asset_uid(loader, "smoke_01")
	_expect(_count_links("lnk_smoke_chg") == 0 and _count_links("lnk_smoke_int") == 1,
		"second interact on deployed smoke canister suppresses on_state_changed but keeps single on_interacted", _fired_links)

	# =========================================================================
	# 4. Legitimate Toggles & Non-Cyclic Chains Preserved
	# =========================================================================
	var blocks_3: Array = [
		{"id": "in_planter_tall", "inst_uid": "sw_01", "pos": [-4.5, 0.0, 0.0], "rot_y": 0.0},
		{"id": "in_floor_lamp", "inst_uid": "tg_a", "pos": [-2.0, 0.0, 0.0], "rot_y": 0.0, "state": {"powered": false}},
		{"id": "in_floor_lamp", "inst_uid": "tg_b", "pos": [0.5, 0.0, 0.0], "rot_y": 0.0, "state": {"powered": false}},
		{"id": "in_floor_lamp", "inst_uid": "tg_c", "pos": [3.0, 0.0, 0.0], "rot_y": 0.0, "state": {"powered": false}}
	]
	var links_3: Array = [
		_make_link("lnk_sw_a", "sw_01", "on_interacted", "tg_a", "toggle_power"),
		_make_link("lnk_a_b", "tg_a", "on_state_changed", "tg_b", "toggle_power"),
		_make_link("lnk_b_c", "tg_b", "on_state_changed", "tg_c", "toggle_power")
	]
	await _load_test_room(game, blocks_3, links_3)

	_reset_logs()
	bus.interact_with_asset_uid(loader, "sw_01")
	var st_a1: bool = bool(loader.find_record_by_uid("tg_a").capabilities.state.powered)
	var st_b1: bool = bool(loader.find_record_by_uid("tg_b").capabilities.state.powered)
	var st_c1: bool = bool(loader.find_record_by_uid("tg_c").capabilities.state.powered)
	_expect(st_a1 and st_b1 and st_c1 and _fired_links.size() == 3,
		"legitimate switch -> toggle_power chain turns A,B,C on cleanly", [st_a1, st_b1, st_c1, _fired_links])

	_reset_logs()
	bus.interact_with_asset_uid(loader, "sw_01")
	var st_a2: bool = bool(loader.find_record_by_uid("tg_a").capabilities.state.powered)
	var st_b2: bool = bool(loader.find_record_by_uid("tg_b").capabilities.state.powered)
	var st_c2: bool = bool(loader.find_record_by_uid("tg_c").capabilities.state.powered)
	_expect((not st_a2) and (not st_b2) and (not st_c2) and _fired_links.size() == 3,
		"second switch press toggles A,B,C back off cleanly", [st_a2, st_b2, st_c2, _fired_links])

	# =========================================================================
	# 5. Recursive Linkage Cycle Protection (self, 2-cycle, 3-cycle, indirect, interact-cycle, depth)
	# =========================================================================
	var blocks_cyc: Array = [
		{"id": "in_floor_lamp", "inst_uid": "cyc_self", "pos": [-5.0, 0.0, -1.5], "rot_y": 0.0, "state": {"powered": false}},
		{"id": "in_floor_lamp", "inst_uid": "cyc_a", "pos": [-3.0, 0.0, -1.5], "rot_y": 0.0, "state": {"powered": false}},
		{"id": "in_floor_lamp", "inst_uid": "cyc_b", "pos": [-1.0, 0.0, -1.5], "rot_y": 0.0, "state": {"powered": false}},
		{"id": "in_floor_lamp", "inst_uid": "cyc_c", "pos": [1.0, 0.0, -1.5], "rot_y": 0.0, "state": {"powered": false}},
		{"id": "in_floor_lamp", "inst_uid": "cyc_entry", "pos": [3.0, 0.0, -1.5], "rot_y": 0.0, "state": {"powered": false}},
		{"id": "in_floor_lamp", "inst_uid": "ic_a", "pos": [-3.0, 0.0, 1.5], "rot_y": 0.0, "state": {"powered": false}},
		{"id": "in_floor_lamp", "inst_uid": "ic_b", "pos": [-1.0, 0.0, 1.5], "rot_y": 0.0, "state": {"powered": false}}
	]
	# 5A. Self-loop + 2-node toggle cycle
	var links_cyc_1: Array = [
		_make_link("lnk_self", "cyc_self", "on_state_changed", "cyc_self", "toggle_power"),
		_make_link("lnk_ab", "cyc_a", "on_state_changed", "cyc_b", "toggle_power"),
		_make_link("lnk_ba", "cyc_b", "on_state_changed", "cyc_a", "toggle_power"),
		_make_link("lnk_int_ab", "ic_a", "on_interacted", "ic_b", "interact"),
		_make_link("lnk_int_ba", "ic_b", "on_interacted", "ic_a", "interact")
	]
	await _load_test_room(game, blocks_cyc, links_cyc_1)

	_reset_logs()
	_expect(bus.invoke_asset_action(loader, "cyc_self", "toggle_power"), "self-loop asset still toggles once")
	_expect(bool(loader.find_record_by_uid("cyc_self").capabilities.state.powered) and _fired_links.is_empty(),
		"self-loop toggle does not recursively re-trigger or oscillate", _fired_links)

	_reset_logs()
	bus.invoke_asset_action(loader, "cyc_a", "toggle_power")
	var ca1: bool = bool(loader.find_record_by_uid("cyc_a").capabilities.state.powered)
	var cb1: bool = bool(loader.find_record_by_uid("cyc_b").capabilities.state.powered)
	_expect(ca1 and cb1 and _count_links("lnk_ab") == 1 and _count_links("lnk_ba") == 0,
		"2-node toggle cycle fires A->B once and blocks B->A re-entry", [ca1, cb1, _fired_links])

	_reset_logs()
	bus.invoke_asset_action(loader, "cyc_a", "toggle_power")
	var ca2: bool = bool(loader.find_record_by_uid("cyc_a").capabilities.state.powered)
	var cb2: bool = bool(loader.find_record_by_uid("cyc_b").capabilities.state.powered)
	_expect((not ca2) and (not cb2) and _count_links("lnk_ab") == 1 and _count_links("lnk_ba") == 0,
		"subsequent top-level toggle on 2-node cycle still flips both cleanly", [ca2, cb2, _fired_links])

	_reset_logs()
	var ic_lbl: String = bus.interact_with_asset_uid(loader, "ic_a")
	var ica1: bool = bool(loader.find_record_by_uid("ic_a").capabilities.state.powered)
	var icb1: bool = bool(loader.find_record_by_uid("ic_b").capabilities.state.powered)
	_expect(not ic_lbl.is_empty() and ica1 and icb1 and _count_links("lnk_int_ab") == 1 and _count_links("lnk_int_ba") == 0,
		"interact mutual cycle does not overflow depth and blocks back-edge", [ica1, icb1, _fired_links])

	_reset_logs()
	_expect(bus.invoke_asset_action(loader, "ic_a", "interact"), "invoke_asset_action('interact') on mutual cycle succeeds safely")
	var ica2: bool = bool(loader.find_record_by_uid("ic_a").capabilities.state.powered)
	var icb2: bool = bool(loader.find_record_by_uid("ic_b").capabilities.state.powered)
	_expect((not ica2) and (not icb2) and _count_links("lnk_int_ab") == 1 and _count_links("lnk_int_ba") == 0,
		"second invoke_asset_action('interact') flips mutual cycle back cleanly", [ica2, icb2, _fired_links])

	# 5B. 3-node cycle + indirect lasso cycle (entry -> b -> c -> b)
	bus.load_links_from_array([
		_make_link("lnk_3_ab", "cyc_a", "on_state_changed", "cyc_b", "toggle_power"),
		_make_link("lnk_3_bc", "cyc_b", "on_state_changed", "cyc_c", "toggle_power"),
		_make_link("lnk_3_ca", "cyc_c", "on_state_changed", "cyc_a", "toggle_power")
	])
	_reset_logs()
	bus.invoke_asset_action(loader, "cyc_a", "toggle_power")
	_expect(
		bool(loader.find_record_by_uid("cyc_a").capabilities.state.powered)
		and bool(loader.find_record_by_uid("cyc_b").capabilities.state.powered)
		and bool(loader.find_record_by_uid("cyc_c").capabilities.state.powered)
		and _count_links("lnk_3_ab") == 1 and _count_links("lnk_3_bc") == 1 and _count_links("lnk_3_ca") == 0,
		"3-node toggle cycle executes A->B->C once and blocks C->A", _fired_links
	)

	bus.load_links_from_array([
		_make_link("lnk_ind_eb", "cyc_entry", "on_state_changed", "cyc_b", "toggle_power"),
		_make_link("lnk_ind_bc", "cyc_b", "on_state_changed", "cyc_c", "toggle_power"),
		_make_link("lnk_ind_cb", "cyc_c", "on_state_changed", "cyc_b", "toggle_power")
	])
	_reset_logs()
	bus.invoke_asset_action(loader, "cyc_entry", "toggle_power")
	_expect(
		bool(loader.find_record_by_uid("cyc_entry").capabilities.state.powered)
		and (not bool(loader.find_record_by_uid("cyc_b").capabilities.state.powered))
		and (not bool(loader.find_record_by_uid("cyc_c").capabilities.state.powered))
		and _count_links("lnk_ind_eb") == 1 and _count_links("lnk_ind_bc") == 1 and _count_links("lnk_ind_cb") == 0,
		"indirect lasso cycle entry->B->C->B blocks C->B without oscillating", _fired_links
	)

	# 5C. MAX_LINK_DEPTH boundary (8 nodes, 7 hops -> stops after 6 hops without dead 7th linkage_fired)
	var depth_blocks: Array = []
	var depth_links: Array = []
	for di in range(8):
		depth_blocks.append({
			"id": "in_floor_lamp",
			"inst_uid": "d_lamp_%d" % di,
			"pos": [-6.0 + float(di) * 1.6, 0.0, 0.0],
			"rot_y": 0.0,
			"state": {"powered": false}
		})
		if di < 7:
			depth_links.append(_make_link("lnk_d_%d" % di, "d_lamp_%d" % di, "on_state_changed", "d_lamp_%d" % (di + 1), "toggle_power"))
	await _load_test_room(game, depth_blocks, depth_links)
	_reset_logs()
	bus.invoke_asset_action(loader, "d_lamp_0", "toggle_power")
	_expect(
		bool(loader.find_record_by_uid("d_lamp_6").capabilities.state.powered)
		and (not bool(loader.find_record_by_uid("d_lamp_7").capabilities.state.powered))
		and _fired_links.size() == ValleyCapabilityBus.MAX_LINK_DEPTH,
		"MAX_LINK_DEPTH stops after 6 hops without firing dead 7th link", _fired_links
	)

	# =========================================================================
	# 6. Unified Action Validation & Autonomy Alignment
	# =========================================================================
	_reset_logs()
	_expect(not bus.can_invoke_action(loader, "d_lamp_0", "nonexistent_action"), "can_invoke_action rejects unknown action")
	_expect(not bus.invoke_asset_action(loader, "d_lamp_0", "nonexistent_action"), "invoke_asset_action rejects unknown action")
	_expect(_fired_links.is_empty() and _mutated_events.is_empty(), "rejected unknown action causes zero side effects")
	_expect(not bus.can_invoke_action(loader, "missing_uid", "interact") and bus.interact_with_asset_uid(loader, "missing_uid").is_empty(),
		"missing uid rejected uniformly across can_invoke_action and interact")
	_expect(bus.can_invoke_action(loader, "d_lamp_0", ""), "empty action_id falls back to primary action when available")

	# Broken link target/action must not fire bogus linkage_fired
	bus.load_links_from_array([
		_make_link("lnk_bad_act", "d_lamp_0", "on_state_changed", "d_lamp_1", "no_such_action"),
		_make_link("lnk_bad_uid", "d_lamp_0", "on_state_changed", "ghost_uid", "toggle_power")
	])
	_reset_logs()
	bus.invoke_asset_action(loader, "d_lamp_0", "toggle_power")
	_expect(_fired_links.is_empty(), "links with invalid action or missing target do not emit bogus linkage_fired", _fired_links)

	# Autonomous life uses unified action judge after runtime capability patch
	var auto_blocks: Array = [
		{"id": "in_floor_lamp", "inst_uid": "auto_lamp_bad", "pos": [-2.0, 0.0, 0.0], "rot_y": 0.0, "state": {"powered": false}},
		{"id": "in_floor_lamp", "inst_uid": "auto_lamp_ok", "pos": [2.0, 0.0, 0.0], "rot_y": 0.0, "state": {"powered": false}}
	]
	await _load_test_room(game, auto_blocks, [], [{"sprite": "whale_front.png", "pos": [0.0, 0.0, 2.0]}])
	game.set_solar_hour(20.0)
	# Build initial affordance cache first, then strip turn_on/toggle_power from auto_lamp_bad via patch
	game.autonomy_director.discover_scene_affordances()
	bus.apply_agent_functional_patch(loader, {
		"define_instance_capabilities": {
			"auto_lamp_bad": {
				"tags": ["lighting"],
				"state": {"powered": false},
				"actions": [{"id": "inspect_pulse", "label": "检视", "mutates": {}, "emits": "on_interacted", "fx": "pulse"}]
			}
		}
	})
	_expect(not bus.can_invoke_action(loader, "auto_lamp_bad", "turn_on"), "patched lamp no longer supports turn_on")
	var auto_step: Dictionary = game.autonomy_director.trigger_autonomous_step_for("whale", "lighting_tender", true)
	await _step(2)
	_expect(bool(auto_step.get("ok", false)) and String(auto_step.get("target_uid", "")) == "auto_lamp_ok"
		and bool(loader.find_record_by_uid("auto_lamp_ok").capabilities.state.powered)
		and not bool(loader.find_record_by_uid("auto_lamp_bad").capabilities.state.powered),
		"autonomy skips patched lamp missing turn_on and lights valid lamp", auto_step)

	# =========================================================================
	# 7. Unified can_use_portal, Same-Building Anti-Bypass & Nav Candidate Filtering
	# =========================================================================
	# 7A. Scene 07: bldg_cliff_cottage + attached door_oak_entry_01 -> independent cottage
	game.load_standalone_scene(6)
	await _step(4)
	game.rebake_nav_graph_now()
	var dest_02: String = "interior://bldg_cliff_cottage"
	var dest_03: String = "res://scenes_data/03_indoor_study_bedroom.json"

	_expect(not bus.can_use_portal(null, "door_oak_entry_01", dest_02) and not bus.can_use_portal(loader, "", dest_02) and not bus.can_use_portal(loader, "door_oak_entry_01", ""),
		"can_use_portal rejects null loader and empty uid/destination")
	_expect(not bus.can_use_portal(loader, "exit_mat_portal", dest_02), "exit_mat_portal rejected in outdoor scene")
	_expect(bus.can_use_portal(loader, "door_oak_entry_01", dest_02), "unlocked door_oak_entry_01 allowed")
	_expect(bus.can_use_portal(loader, "bldg_cliff_cottage", dest_02), "unlocked bldg_cliff_cottage allowed")
	_expect(not bus.can_use_portal(loader, "door_oak_entry_01", dest_03) and not bus.can_use_portal(loader, "bldg_cliff_cottage", dest_03),
		"can_use_portal rejects destination mismatch")

	var portals_open_07: Array[Dictionary] = nav.collect_active_scene_portals(loader, Vector3.ZERO)
	var found_open_07: Dictionary = nav.find_portal_leading_to_target(loader, Vector3.ZERO, dest_02, "")
	_expect(not portals_open_07.is_empty() and String(found_open_07.get("portal_uid", "")) == "door_oak_entry_01",
		"nav finds unlocked door_oak_entry_01 in Scene 07", found_open_07)

	# Lock door_oak_entry_01 -> BOTH door AND same building portal must be blocked!
	_expect(bus.invoke_asset_action(loader, "door_oak_entry_01", "toggle_lock"), "lock door_oak_entry_01 succeeds")
	_expect(not bus.can_use_portal(loader, "door_oak_entry_01", dest_02), "locked door_oak_entry_01 blocked")
	_expect(not bus.can_use_portal(loader, "bldg_cliff_cottage", dest_02),
		"same-building portal bldg_cliff_cottage blocked when attached door is locked (anti-bypass)")
	var portals_locked_07: Array[Dictionary] = nav.collect_active_scene_portals(loader, Vector3.ZERO)
	var found_locked_07: Dictionary = nav.find_portal_leading_to_target(loader, Vector3.ZERO, dest_02, "")
	_expect(portals_locked_07.is_empty() and found_locked_07.is_empty(),
		"nav candidate filter removes both locked door and its building portal", [portals_locked_07, found_locked_07])

	# Unbind door portal_to while STILL locked -> attached locked door still prevents building bypass
	var door_rec_07: Dictionary = loader.find_record_by_uid("door_oak_entry_01")
	loader.bind_portal_target_on_node(door_rec_07.node, "")
	_expect(not bus.can_use_portal(loader, "bldg_cliff_cottage", dest_02),
		"attached locked door without portal_to still blocks same building portal")
	# Unlock the unlinked door -> door itself has no portal_to (false), building portal restored (true)
	bus.invoke_asset_action(loader, "door_oak_entry_01", "toggle_lock")
	_expect(not bus.can_use_portal(loader, "door_oak_entry_01", dest_02) and bus.can_use_portal(loader, "bldg_cliff_cottage", dest_02),
		"unbound door returns false while unlocked building portal returns true")
	# Rebind door to dest_02 -> door works again
	loader.bind_portal_target_on_node(door_rec_07.node, dest_02)
	_expect(bus.can_use_portal(loader, "door_oak_entry_01", dest_02), "rebound unlocked door returns true")

	# 7B. Scene 05: multiple buildings — locking one building's door only blocks THAT building
	game.load_standalone_scene(4)
	await _step(4)
	game.rebake_nav_graph_now()
	dest_02 = "interior://bldg_bakery_2f"
	dest_03 = "interior://bldg_stone_annex"
	var dest_04: String = "interior://bldg_herbalist_mansard"

	bus.invoke_asset_action(loader, "door_oak_entry_14", "toggle_lock")
	_expect(not bus.can_use_portal(loader, "door_oak_entry_14", dest_02) and not bus.can_use_portal(loader, "bldg_bakery_2f", dest_02),
		"Scene 05 locking door_oak_entry_14 blocks both door and bldg_bakery_2f")
	_expect(bus.can_use_portal(loader, "door_oak_entry_23", dest_04) and bus.can_use_portal(loader, "bldg_herbalist_mansard", dest_04),
		"Scene 05 other building with unlocked door stays usable")
	_expect(bus.can_use_portal(loader, "bldg_stone_annex", dest_03),
		"Scene 05 doorless building portal stays usable")
	_expect(nav.find_portal_leading_to_target(loader, Vector3.ZERO, dest_02, "").is_empty(),
		"Scene 05 nav finds no portal to 02 while bldg_bakery_2f door is locked")

	# Spawn a separate unlocked freestanding door to dest_02 -> nav must select THAT alternate portal
	var alt_door: Node3D = loader.spawn_block_from_entry({
		"id": "door_oak_entry",
		"inst_uid": "door_alt_open_02",
		"pos": [0.0, 0.0, 2.2],
		"rot_y": 0.0,
		"portal_to": dest_02
	}, false)
	await _step(3)
	game.rebake_nav_graph_now()
	var found_alt_05: Dictionary = nav.find_portal_leading_to_target(loader, Vector3(0.0, 0.0, 4.0), dest_02, "")
	_expect(alt_door != null and String(found_alt_05.get("portal_uid", "")) == "door_alt_open_02",
		"nav skips locked building/door and selects alternate unlocked portal", found_alt_05)

	# 7C. Scene 02: indoor exit_mat_portal
	game.load_standalone_scene(1)
	await _step(4)
	game.rebake_nav_graph_now()
	dest_02 = "res://scenes_data/02_indoor_parlor_kitchen.json"
	var dest_01: String = "res://scenes_data/01_outdoor_village.json"

	_expect(bus.can_use_portal(loader, "exit_mat_portal", dest_01), "indoor exit_mat_portal allowed for matching exit_portal_to")
	_expect(not bus.can_use_portal(loader, "exit_mat_portal", dest_02), "indoor exit_mat_portal rejects wrong destination")
	_expect(not bus.can_use_portal(loader, "bldg_bakery_2f", dest_02) and not bus.can_use_portal(loader, "door_oak_entry_14", dest_02),
		"outdoor portal uids rejected inside indoor scene")
	var indoor_exit_p: Dictionary = nav.find_portal_leading_to_target(loader, Vector3.ZERO, dest_01, "")
	_expect(String(indoor_exit_p.get("portal_uid", "")) == "exit_mat_portal",
		"nav finds indoor exit_mat_portal when unlocked", indoor_exit_p)

	loader.room_spec["exit_locked"] = true
	_expect(not bus.can_use_portal(loader, "exit_mat_portal", dest_01), "exit_locked=true blocks exit_mat_portal")
	_expect(nav.find_portal_leading_to_target(loader, Vector3.ZERO, dest_01, "").is_empty(),
		"nav filters exit_mat_portal when exit_locked=true")

	loader.room_spec["exit_locked"] = false
	loader.room_spec["exit_portal_to"] = ""
	_expect(not bus.can_use_portal(loader, "exit_mat_portal", dest_01), "empty exit_portal_to blocks exit_mat_portal")

	print("WORLD_RULES_CHECK ", checks, " checks, ", failures, " failures")
	game.queue_free()
	await process_frame
	quit(1 if failures > 0 else 0)
