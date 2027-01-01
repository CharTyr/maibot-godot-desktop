extends SceneTree
const Onboarding = preload("res://scripts/isle/facilities/isle_onboarding.gd")
const Kernel = preload("res://scripts/isle/core/isle_kernel.gd")
const Map = preload("res://scripts/isle/world/isle_tile_map.gd")
const Generator = preload("res://scripts/isle/world/isle_island_gen.gd")
const Fishing = preload("res://scripts/isle/activities/isle_fishing.gd")
const Nav = preload("res://scripts/isle/world/isle_tile_nav.gd")
const Daily = preload("res://scripts/isle/world/isle_day_rollover.gd")
const SkyGifts = preload("res://scripts/isle/activities/isle_sky_gifts.gd")
const Trees = preload("res://scripts/isle/activities/isle_trees.gd")
const CabinUi = preload("res://scripts/isle/ui/isle_cabin_ui.gd")
var passed := 0
var failed := 0
var k: Kernel


func _initialize() -> void:
	call_deferred("_run")


func check(ok: bool, label: String, detail: Variant = "") -> void:
	if ok:
		passed += 1
		print("[PASS] ", label)
	else:
		failed += 1
		push_error("[FAIL] %s %s" % [label, detail])


func _pitch_near_spawn() -> Vector2i:
	var base := k.get_player_cell()
	var site := Vector2i(-1, -1)
	for r in range(1, 32):
		for x in range(-r, r + 1):
			var c := base + Vector2i(x, -r)
			if Onboarding.can_pitch_tent_at(k.tile_map, c.x, c.y):
				site = c
				break
		if site.x >= 0:
			break
	k._do_pitch_tent(site)
	check(k.onboarding.player_tent_cell == site and site.x >= 0, "pitch nearby")
	return site


func submit(cd: Dictionary, verb: String, args: Dictionary, rid: String) -> Dictionary:
	var gw := k.resident_gateway
	return gw._handle_action_submit(cd, cd.char_id, {"request_id": rid, "verb": verb, "args": args, "epoch": gw.get_world_epoch(), "lease_id": cd.lease_id}, Time.get_ticks_msec())


func login(cid: String, index: int) -> Dictionary:
	var cd := {"id": index}
	var gw := k.resident_gateway
	var creds = gw.issue_credential(cid)
	var auth = gw._handle_authenticate(cd, {"char_id": cid, "token": creds.token, "lease_ttl_ms": 60000}, Time.get_ticks_msec())
	check(auth.ok and k.autonomy.get_owner(cid) == "agent", "lease " + cid)
	return cd


func confirm_ticket(at: Variant = null) -> void:
	var menu := k.ui_root.context_menu
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.position = menu._row_rects[0].get_center() if at == null else at
	click.pressed = true
	menu._input(click)


func interact_at(pos: Vector3) -> void:
	var actions := k.resolve_world_actions({"ok": true, "indoor": true, "pos": pos})
	if actions.is_empty():
		check(false, "missing action", pos)
		return
	k._dispatch_rimworld_action(actions[0])
	for i in 900:
		if not k.player_controller.is_moving():
			break
		k.player_controller._process(1.0 / 60.0)
		k.interior_stage.tick(1.0 / 60.0)


func through(target: String) -> void:
	var stage := k.interior_stage
	for link in stage.current_mask_info.links:
		if link.target_room == target:
			var box: AABB = link.door_box
			var hit := k.resolve_world_actions({"ok": true, "indoor": true, "pos": box.get_center(), "ray_origin": box.get_center() + Vector3.UP * 5, "ray_dir": Vector3.DOWN})
			check(not hit.is_empty() and hit[0].kind == "switch_room" and hit[0].target_room == target, "door mesh hit " + target)
			var c: Vector2 = link.rect.get_center()
			interact_at(Vector3(c.x, 0, c.y))
			check(stage.is_active and stage.room_id == target and not k.ui_root.dialogue.is_open, "walk through door to " + target, stage.room_id)
			check_cabin_floor()
			return
	check(false, "missing room link", target)


func check_cabin_floor() -> void:
	var stage := k.interior_stage
	var spec = stage.current_spec
	var mat = stage.catalog.indoor_floor_mat
	var half_size := Vector2(spec.width_m, spec.depth_m) * 0.5
	check(mat.get_shader_parameter("room_half_xz") == half_size, "floor covers " + stage.room_id)
	if stage.room_id == "main":
		var lights: Array = mat.get_shader_parameter("indoor_win_size")
		check(mat.get_shader_parameter("indoor_win_count") == 1 and lights[0].y == 0.0, "hall uses ambient light without side-room windows")


func check_counter_sale(ledger: IsleCabinLedgerModal) -> void:
	var stage := k.interior_stage
	var counter: Vector3 = stage.get_furniture_entry("counter").world_pos
	var ray := Vector3(0, -tan(deg_to_rad(28.5)), -1).normalized()
	var top := counter + Vector3.UP * 0.9
	var hit := {"ok": true, "indoor": true, "pos": top - ray * (top.y / ray.y), "ray_origin": top - ray * 12.0, "ray_dir": ray}
	var hover := k.resolve_world_actions(hit, true)
	check(hover.size() == 1 and hover[0].label == "出售物品", "counter hover advertises selling", hover)
	var before := k.wallet.pocket_bells
	k._on_world_left_clicked(Vector2(330, 207), hit)
	check(ledger.is_open and ledger.active_tab == "sell" and ledger._selected_sell_slots.is_empty() and not k.ui_root.context_menu.is_open and not k.player_controller.is_moving(), "one counter click opens the sell tab without a walk or menu")
	check(k.wallet.pocket_bells == before, "opening the counter does not sell anything")
	ledger.close_modal()
	var partner_pos := Vector3(-0.25, 0, -2.75)
	stage.spawn_indoor_npc("starter_uchi", partner_pos, Vector2.DOWN, {}, "青禾")
	var head := partner_pos + Vector3.UP * 1.9
	var partner_hit := {"ok": true, "indoor": true, "pos": head - ray * (head.y / ray.y), "ray_origin": head - ray * 12.0, "ray_dir": ray}
	var talk := k.resolve_world_actions(partner_hit)
	check(not talk.is_empty() and talk[0].kind == "partner_chat", "partner above the counter is still clickable", talk)
	var sell := k.resolve_world_actions(hit)
	check(sell.size() == 1 and sell[0].kind == "cabin_sell", "counter remains clickable with the partner behind it", sell)
	stage.remove_indoor_npcs_except([])


func click_ledger(ledger: IsleCabinLedgerModal, rect: Rect2) -> void:
	for down in [true, false]:
		var click := InputEventMouseButton.new()
		click.button_index = MOUSE_BUTTON_LEFT
		click.pressed = down
		click.position = rect.get_center()
		ledger._gui_input(click)


func select_sale_item(ledger: IsleCabinLedgerModal, id: String) -> void:
	for page in ledger._total_pages:
		ledger._page = page
		ledger._compute_layout()
		for card in ledger._card_rects:
			if card.entry.id == id:
				click_ledger(ledger, card.rect)
				return
	check(false, "missing sale item", id)


func check_partial_sale(ledger: IsleCabinLedgerModal) -> void:
	k.pockets.add_item("tree_branch", 14)
	k.pockets.add_item("stone", 5)
	var stones := k.pockets.count_item("stone")
	var balance := k.wallet.pocket_bells
	var branch_price := CabinUi.Shop.quote_single_unit_sell({"id": "tree_branch", "qty": 1}, k.db, k.onboarding.native_fruit)
	var stone_price := CabinUi.Shop.quote_single_unit_sell({"id": "stone", "qty": 1}, k.db, k.onboarding.native_fruit)
	CabinUi.list_items(k, true)
	select_sale_item(ledger, "tree_branch")
	check(ledger._qty_input.visible and ledger._selected_sell_payout().units == 1, "stack starts at one unit")
	click_ledger(ledger, ledger._qty_buttons.all)
	click_ledger(ledger, ledger._qty_buttons.plus)
	check(ledger._selected_sell_payout().units == 14, "all and plus respect available quantity")
	click_ledger(ledger, ledger._qty_buttons.minus)
	check(ledger._selected_sell_payout().units == 13, "minus updates the stack subtotal")
	for down in [true, false]:
		var click := InputEventMouseButton.new()
		click.button_index = MOUSE_BUTTON_LEFT
		click.pressed = down
		click.position = ledger._qty_input.get_global_rect().get_center()
		ledger.get_viewport().push_input(click, true)
	check(ledger._qty_input.has_focus() and ledger._qty_input.get_selected_text() == "13", "clicking the amount selects the previous number", [ledger._qty_input.get_global_rect(), ledger.get_viewport().gui_get_focus_owner()])
	for digit in [KEY_1, KEY_2]:
		var event := InputEventKey.new()
		event.keycode = digit
		event.unicode = digit
		event.pressed = true
		ledger.get_viewport().push_input(event, true)
	await process_frame # LineEdit coalesces text_changed until the end of input dispatch.
	check(ledger._selected_sell_payout().units == 12, "direct numeric entry replaces the selection")
	select_sale_item(ledger, "stone")
	click_ledger(ledger, ledger._qty_buttons.plus)
	var expected := 12 * branch_price + 2 * stone_price
	var pay := ledger._selected_sell_payout()
	check(pay.units == 14 and pay.total == expected and pay.entries.size() == 2, "batch preview sums two partial stacks", pay)
	click_ledger(ledger, ledger._cta_rect)
	check(k.pockets.count_item("tree_branch") == 2 and k.pockets.count_item("stone") == stones - 2 and k.wallet.pocket_bells == balance + expected, "partial batch retains unsold units and credits the displayed total")
	check(ledger._selected_sell_slots.is_empty() and not ledger._qty_input.visible, "remaining stacks are unselected after sale")
	ledger.close_modal()


func check_displays(expected: int) -> void:
	var stage := k.interior_stage
	var reachable := 0
	for item in stage.get_room_items():
		var entry = stage.get_furniture_entry(item.uid)
		var acts := k.resolve_world_actions({"ok": true, "indoor": true, "pos": entry.world_pos})
		if acts.is_empty() or not stage.walk.find_path_world(k.player_actor.current_anchor_pos, acts[0].stand_pos).ok:
			check(false, "blocked display", item)
			continue
		if item.get("fixture") in ["mannequin", "accessory_stand"]:
			var fnode = stage.get_furniture_node(item.uid)
			var expect_rig_name := "MannequinRig" if item.get("fixture") == "mannequin" else "AccessoryRig"
			var rig = fnode.get_node_or_null(expect_rig_name) if fnode != null else null
			check(rig != null and fnode.get_node_or_null("Garment") == null and rig.get("surfaces") is Array and (rig.get("surfaces") as Array).size() > 0, "3D voxel " + String(item.get("fixture")) + " rig on display", item.id)
		if item.uid.begins_with("cabin_"):
			if acts[0].kind == "cabin_buy" and acts[0].uid == item.uid:
				reachable += 1
			else:
				check(false, "wrong product", item)
	check(reachable == expected, "reachable merchandise in " + stage.room_id, reachable)


func _maps() -> void:
	for i in 6:
		var lake := Map.new()
		var island := Map.new()
		Generator.generate_island(lake, 20260404, i, "north", "湖畔", true)
		Generator.generate_island(island, 20260404, i)
		var trees := func(p): return p.kind.ends_with("_tree")
		var nav := Nav.new()
		nav.setup(lake)
		var path := nav.find_path_cells(lake.get_airport_tile(), lake.get_plaza_origin() + Vector2i(2, 4))
		var dock := lake.get_airport_tile()
		check(path.ok and lake.get_walkable_land(dock.x, dock.y - 2), "lake %d pier approach open and walkable" % i)
		check(path.ok and lake.validate_state().is_empty(), "lake %d dock to plaza" % i, path)
		check(lake.placements.values().filter(trees).size() > island.placements.values().filter(trees).size(), "lake %d forest" % i)
		check(lake.get_height(0, 46) == 3 and lake.get_height(54, 0) == 3 and lake.get_height(111, 46) == 3, "lake %d ridges" % i)
		check(Fishing.detect_water_habitat(lake, Vector2i(50, 94)) == "pond" and Fishing.detect_water_habitat(island, Vector2i(50, 94)) == "sea", "lake %d fresh water" % i)


func _run() -> void:
	_maps()
	var path := OS.get_user_data_dir().path_join("household_%d" % Time.get_ticks_usec())
	var args := PackedStringArray(["--isle-slot=household", "--isle-seed=20260404", "--isle-sim-utc=1781488800", "--no-resident-gateway"])
	k = Kernel.new()
	root.add_child(k)
	check(k.boot(null, args, path).ok, "fresh")
	_check_shop_days()
	var shop := k.villagers.cabin
	check(shop.valid() and shop.stock.size() == 58 and shop.stock.keys().all(func(id): return k.db.get_item(id).get("buy_price", 0) > 0), "all 58 products priced")
	var old := {"serial": 18, "stock": {}, "inbound": {"furn_wooden_chair": 44}, "orders": [], "known": ["furn_wooden_chair"]}
	var initial := ["furn_bookshelf", "furn_plush_sofa", "furn_wooden_table", "furn_potted_plant", "furn_record_player",
		"canvas_tee", "canvas_dress", "coat_check", "dress_whale", "tool_flimsy_rod", "tool_flimsy_net", "tool_flimsy_axe", "tool_flimsy_shovel",
		"tool_flimsy_watering_can", "seed_rose_red", "start_tomato", "fruit_apple"]
	for i in initial.size():
		old.stock[initial[i]] = "cabin_%d" % (i + 1)
	var migrated := CabinUi.Cabin.new()
	migrated.from_dict(old)
	check(migrated.valid() and migrated.serial == 58 and migrated.stock.size() == 57 and migrated.inbound.furn_wooden_chair == 44 and not migrated.stock.has("furn_wooden_chair") and migrated.stock.furn_bookshelf == "cabin_1", "existing stock, empty slots and orders preserved")
	var ui: IsleOnboardingUi = k.ui_root.onboarding_ui
	ui._name_edit.text = "小满"
	ui._on_next()
	ui._on_next()
	ui._on_next()
	var previous_ground := k.terrain_chunks.get_child(0)
	ui._region_btn.pressed.emit()
	check(not k.tile_map.is_lake() and not previous_ground.is_queued_for_deletion(), "preview input preserves the previous vista until ready")
	for tick in 1024:
		if not ui._region_preview_pending:
			break
		ui._process(0.016)
	var obsolete := k._checkin_stage
	k._step_checkin_preview()
	ui.chosen_layout = 1
	ui._request_region_preview()
	k._step_checkin_preview()
	check(not is_instance_valid(obsolete) and not k.tile_map.is_lake(), "replaced preview releases detached terrain and keeps previous live scene")
	for tick in 1024:
		if not ui._region_preview_pending:
			break
		ui._process(0.016)
	check(k._checkin_stage != null and not k.tile_map.is_lake() and not previous_ground.is_queued_for_deletion(), "staging keeps the live map and collision window intact")
	var candidate := k._checkin_stage.tile_map
	var anchor := k._get_checkin_harbor_vista_anchor(k._live_time_s, candidate)
	var view := Map.world_to_cell(anchor.x, anchor.z)
	check(k._checkin_stage._active_center_acre == Map.cell_to_acre(view.x, view.y), "preload the selected bay before publishing")
	var ferry := candidate.get_airport_tile()
	var square := candidate.get_plaza_origin() + Vector2i(3, 5)
	check(view.x > mini(ferry.x, square.x) and view.x < maxi(ferry.x, square.x), "frame the ferry and lakeside walk together")
	var steps := 0
	while k._checkin_stage != null and steps < 1024:
		k._step_checkin_preview()
		steps += 1
	check(steps > 1 and k._checkin_stage == null, "preview ground built over multiple frames")
	check(k.tile_map.is_lake() and previous_ground.is_queued_for_deletion() and k.terrain_chunks.get_active_acre_count() > 0, "lake preview replaces visible terrain before check-in")
	for size in [Vector2(540, 360), Vector2(800, 500), Vector2(1320, 828)]:
		ui.size = size
		var audit := ui.get_layout_audit()
		check(ui._region_btn.visible and audit.overflow == 0 and audit.internal_overlaps == 0, "map controls " + str(size), audit)
	var expected_lake := Map.new()
	Generator.generate_island(expected_lake, k.session.world_seed, 1, "north", "双溪湖", true)
	check(k.tile_map.export_state() == expected_lake.export_state(), "live vista uses selected lake")
	var chunks := k.terrain_chunks
	var prepared_grid := chunks._grid_data_bytes.duplicate()
	var prepared_depth := chunks._water_depth_bytes.duplicate()
	chunks.sync_grid_data_texture()
	check(prepared_grid == chunks._grid_data_bytes and prepared_depth == chunks._water_depth_bytes, "prepared terrain and water textures match live rebuild")
	for key in chunks._chunks:
		var chunk: Dictionary = chunks._chunks[key]
		check(chunks.is_chunk_ready(key) and chunk.root.get_parent() == chunks and chunk.land_body.is_inside_tree(), "published terrain and colliders " + str(key))
	ui._on_next()
	ui._on_next()
	check(k.tile_map.ground_arr == expected_lake.ground_arr and k.tile_map.height_arr == expected_lake.height_arr and k.tile_map.landmarks.gen_params == expected_lake.landmarks.gen_params, "formal check-in preserves selected terrain")
	k.ui_root.dialogue.close_dialogue()
	if k.villagers.cabin_pending:
		k._do_place_partner_cabin(k.tile_map.get_plaza_cabin_cell(), false)
		check(not k.villagers.cabin_pending and k.pockets.count_item("partner_cabin_kit") == 0, "place partner cabin on plaza")
	check(k.tile_map.is_lake() and not k.sea_field.is_swimmable(50, 93) and k.onboarding.island_name == "双溪湖", "lake checkin")
	check(k.ui_root.settings_modal._resident_ids() == ["clover", "starter_uchi"], "settings both identities")
	k._open_profiles()
	k.ui_root.dialogue.close_dialogue("starter_uchi")
	k.ui_root.profile_editor.editor.text = "## 性格\n喜欢安静"
	k.ui_root.profile_editor.apply.pressed.emit()
	k._on_studio_open_requested("manager")
	k.ui_root.close_character_studio()
	var recipe := preload("res://scripts/valley_character_maker.gd").new_recipe()
	recipe.hair = 3
	k._on_studio_applied(recipe, "青禾")
	check(k.db.get_npc_name("starter_uchi") == "青禾" and k.world_props.get_npc_actor("starter_uchi").character_spec.name == "青禾" and k.villagers.manager_recipe.hair == 3 and k.onboarding.player_name == "小满", "independent appearance")
	check(k.villagers.document("starter_uchi").revision == 1 and k.villagers.document("clover").revision == 0, "independent documents")
	var tree_count := k.tile_map.placements.values().filter(func(p): return p.kind == "fruit_tree" and int(p.get("fruit_count", 3)) > 0).size()
	k.hero_life.tick(k, 46.0)
	check(not k.hero_life.walking, "initial quiet time")
	k.hero_life.tick(k, 255.0)
	check(k.hero_life.walking and k.player_controller.is_moving(), "starts real walk")
	k._on_world_left_clicked(Vector2.ZERO, {})
	check(not k.hero_life.walking and not k.player_controller.is_moving(), "player interrupts local walk")
	k.hero_life.tick(k, 46.0)
	check(not k.hero_life.walking, "interruption does not cause immediate replan")
	k.hero_life.tick(k, k.hero_life.routine.quiet + 1)
	check(k.hero_life.walking, "next opportunity after quiet time")
	var hero := login("clover", 1)
	## A lease only changes who may issue SUBSEQUENT commands: an in-flight local route keeps
	## walking (no interrupted route, no orphaned pending action, no stuck busy state).
	check(k.hero_life.walking and k.player_controller.is_moving(), "agent lease preserves the in-flight local walk")
	k.hero_life.tick(k, 46.0)
	check(k.hero_life.walking and k.player_controller.is_moving() and k.wallet.pocket_bells == 0, "no double control while the lease is held")
	k.hero_life.interrupt(k)
	check(not k.hero_life.walking and not k.player_controller.is_moving() and not k.player_controller.is_busy_with_action(), "explicit interrupt stops the local walk without an orphan pending action")
	var gw := k.resident_gateway
	var obs = gw._handle_observe("clover")
	check(not obs.isle.moving and obs.isle.cell == [k.get_player_cell().x, k.get_player_cell().y], "agent can verify arrival")
	check(obs.ok and obs.isle.role == "hero" and not obs.isle.targets.is_empty() and obs.isle.document.revision == 0, "bound observation")
	var manager := login("starter_uchi", 2)
	var shop_view: Dictionary = gw._handle_observe("starter_uchi").isle.shop
	check(not obs.isle.has("shop") and shop_view.fixtures.furniture.size() == 20 and shop_view.warehouse.size() == 9, "manager sees fixtures and reserve")
	var piano: String = k.villagers.cabin.stock.furn_piano_upright
	var tub: String = shop_view.warehouse.find_key("furn_clawfoot_bathtub")
	var swap := {"department": "furniture", "slot": 7, "expected_uid": piano, "stock_id": tub}
	check(submit(hero, "arrange_display", swap, "refuse").get("reason") == "wrong_role", "only manager can display")
	k.save_store._test_fail_before_rename = true
	var rollback := submit(manager, "arrange_display", swap, "failure")
	k.save_store._test_fail_before_rename = false
	check(not rollback.ok and k.villagers.cabin.stock.get("furn_piano_upright") == piano and k.villagers.cabin.warehouse.has(tub), "failed move restores both locations")
	var move := submit(manager, "arrange_display", swap, "swap")
	check(move.ok and submit(manager, "arrange_display", swap, "swap").get("replayed", false) and k.villagers.cabin.warehouse.get(piano) == "furn_piano_upright" and k.villagers.cabin.stock.get("furn_clawfoot_bathtub") == tub, "agent move and replay", move)
	check(submit(manager, "arrange_display", swap, "stale_display").get("reason") == "display_changed", "reject stale display")
	check(k.villagers.cabin.valid(), "valid after agent changes")
	var edit := submit(hero, "edit_document", {"text": "喜欢果树", "revision": 0, "char_id": "starter_uchi"}, "write")
	check(edit.ok and k.villagers.document("starter_uchi").text == "## 性格\n喜欢安静" and k.villagers.document("clover").text == "喜欢果树", "identity bound document", edit)
	check(not submit(hero, "edit_document", {"text": "覆盖", "revision": 0}, "stale").ok, "reject stale edits")
	gw.revoke_resident("clover")
	await physics_frame
	await physics_frame
	check(k.autonomy.get_owner("clover") == "autonomy", "lease release")
	k.hero_life.tick(k, k.hero_life.routine.quiet + 46.0)
	for i in 1200:
		if not k.player_controller.is_moving():
			break
		k.player_controller._process(1.0 / 60.0)
	var remaining := k.tile_map.placements.values().filter(func(p): return p.kind == "fruit_tree" and int(p.get("fruit_count", 3)) > 0).size()
	check(remaining == tree_count - 1 and k.wallet.pocket_bells == 200 and k.pockets.count_item(k.trees.native_fruit) == 1, "real harvest, keep one and sell surplus", [remaining, tree_count, k.wallet.pocket_bells, k.get_player_cell()])
	var chair := "furn_wooden_chair"
	var uid: String = k.villagers.cabin.stock[chair]
	check(not k.villagers.cabin.buy(k, chair, uid).ok and k.villagers.cabin.stock[chair] == uid, "unaffordable purchase preserves display")
	k.wallet.credit_bells(20000)
	# Headless boot has no scene loader. Mount the real room shell and its shared floor material.
	var catalog := ValleyCatalog.new()
	catalog.load_all()
	k.interior_stage.catalog = catalog
	var floor_mat := catalog.get_indoor_floor_material({}, 13.0, 11.0, 1.5)
	catalog.clear_indoor_daylight_field()
	check(floor_mat.get_shader_parameter("room_half_xz") == Vector2(13, 11) and floor_mat.get_shader_parameter("door_x") == 1.5, "lighting preserves floor geometry and entry offset")
	k._on_pending_action_arrived({"kind": "shop"})
	check(not k.ui_root.dialogue.is_open, "no room menu")
	await physics_frame
	await physics_frame
	for i in 2400:
		if not k.player_controller.is_moving():
			break
		k.player_controller._process(1.0 / 60.0)
	check(k.interior_stage.site_id == "manager_cabin" and k.interior_stage.room_id == "main", "walk from orchard to south door", k.get_player_cell())
	if not k.interior_stage.is_active:
		CabinUi.enter(k)
	check_cabin_floor()
	var stage := k.interior_stage
	check(stage.current_spec.room_doors.size() == 3 and stage.current_mask_info.links.size() == 4 and not stage.current_spec.editable, "front lobby with three side passages and upstairs stairs")
	check(submit(manager, "arrange_display", swap, "occupied").get("reason") == "shop_occupied", "no moving displays under visitor")
	k._on_pending_action_arrived({"kind": "cabin_ledger"})
	var ledger: IsleCabinLedgerModal = k.ui_root.cabin_ledger_modal
	check(ledger != null and ledger.is_open and ledger.active_tab == "ledger" and ledger.ledger_entries.size() >= 9 and ledger.ledger_stored_count == 9, "counter shows stored and incoming units")
	check(not ledger._cta_rect.has_area(), "ledger tab has no purchase button")
	if not ledger._card_rects.is_empty():
		var click_ro := InputEventMouseButton.new()
		click_ro.button_index = MOUSE_BUTTON_LEFT
		click_ro.pressed = true
		click_ro.position = (ledger._card_rects[0]["rect"] as Rect2).get_center()
		ledger._gui_input(click_ro)
	check(k.wallet.pocket_bells == 20200 and k.villagers.cabin.warehouse.size() == 9, "ledger is read only")
	ledger.close_modal()
	check_counter_sale(ledger)
	through("left")
	check_displays(20)
	var entry = k.interior_stage.get_furniture_entry(uid)
	var acts := k.resolve_world_actions({"ok": true, "indoor": true, "pos": entry.world_pos})
	check(acts.size() == 1 and acts[0].kind == "cabin_buy" and acts[0].uid == uid, "click real display")
	var origin := k.player_actor.current_anchor_pos
	var chair_hit := {"ok": true, "indoor": true, "pos": entry.world_pos}
	k._on_world_left_clicked(Vector2(30, 120), chair_hit)
	var menu := k.ui_root.context_menu
	check(menu.is_open and not k.player_controller.is_moving() and k.wallet.pocket_bells == 20200, "show price at chair without moving")
	check(menu._ticket.footprint == CabinUi.Layout.get_item_footprint(chair, k.db) and menu._ticket.balance == "买后余 18,760 G", "price and floor footprint")
	confirm_ticket(menu.get_popup_bounds().get_center())
	check(menu.is_open and k.pockets.count_item(chair) == 0, "clicking the preview never pays")
	var balance := k.wallet.pocket_bells
	k.wallet.pocket_bells = 1000
	CabinUi.refresh(k)
	confirm_ticket()
	check(menu.is_open and menu._ticket.balance == "还差 440 G" and k.wallet.pocket_bells == 1000, "unaffordable ticket")
	k.wallet.abd_bells = 440
	CabinUi.refresh(k)
	check(menu._ticket.status.is_empty() and menu._ticket.balance == "买后余 0 G", "bank funds cover exact price")
	k.wallet.abd_bells = 0
	k.wallet.pocket_bells = balance
	var saved_slots := k.pockets.slots.duplicate(true)
	k.pockets.slots.fill({"id": chair, "qty": 1})
	CabinUi.refresh(k)
	confirm_ticket()
	check(menu.is_open and menu._ticket.status == "口袋满了" and k.wallet.pocket_bells == balance, "full pocket blocks payment")
	k.pockets.slots = saved_slots
	CabinUi.refresh(k)
	k.save_store._test_fail_before_rename = true
	confirm_ticket()
	k.save_store._test_fail_before_rename = false
	check(k.wallet.pocket_bells == balance and k.pockets.count_item(chair) == 0 and k.villagers.cabin.stock[chair] == uid, "transaction rollback")
	k._on_world_left_clicked(Vector2(30, 120), chair_hit)
	confirm_ticket()
	check(k.player_actor.current_anchor_pos == origin and not k.player_controller.is_moving(), "buy from entrance")
	check(k.interior_stage.get_furniture_node(uid) == null and not k.villagers.cabin.stock.has(chair) and k.pockets.count_item(chair) == 1, "sale clears display")
	check(not k.villagers.cabin.buy(k, chair, uid).ok and k.wallet.pocket_bells == balance - 1440, "no double sale")
	through("main")
	through("clothes")
	check_displays(14)
	check(not k.switch_interior_room("right").ok, "no shortcut through wall")
	var prev_bottom_before_top := String(k.closet.equipped.get("bottom", ""))
	var dress: String = k.villagers.cabin.stock.dress_whale
	var skirt_wm_uid: String = k.villagers.cabin.stock.skirt_whale_maid
	check(stage.get_furniture_entry(dress).get("fixture") == "mannequin" and stage.get_furniture_entry(skirt_wm_uid).get("fixture") == "mannequin", "split top and matching skirt displayed as independent 3D mannequins")
	var fitting_origin := k.player_actor.current_anchor_pos
	var dress_hit := {"ok": true, "indoor": true, "pos": stage.get_furniture_entry(dress).world_pos}
	k._on_world_left_clicked(Vector2(440, 210), dress_hit)
	check(menu.is_open and not k.player_controller.is_moving() and String(menu._ticket.get("slot_badge", "")) == "上装", "mannequin price ticket shows honest 上装 slot badge")
	menu._layout_ticket(Vector2(1320, 828))
	check(not menu.get_popup_bounds().has_point(Vector2(440, 210)), "preview leaves the selected mannequin visible")
	var fitting: Array = menu._ticket.views
	check(fitting.size() == 3 and fitting[0].get_image().get_data() != fitting[1].get_image().get_data(), "mannequin shows multiple angles")
	confirm_ticket(Vector2(1, 1))
	check(not menu.is_open and k.villagers.cabin.stock.dress_whale == dress, "cancel keeps dress")
	k._on_world_right_clicked(Vector2(535, 358), dress_hit)
	menu._layout_ticket(Vector2(540, 360))
	check(Rect2(0, 0, 540, 360).encloses(menu.get_popup_bounds()) and menu.ticket_action().uid == dress, "right-click fitting stays on compact screen")
	menu.close_menu()
	# Even when all 20 gathering pocket slots are completely full, buying clothes on a mannequin goes straight into IsleCloset!
	var saved_clothes_pockets := k.pockets.slots.duplicate(true)
	k.pockets.slots.fill({"id": "wood_normal", "qty": 30})
	k._on_world_left_clicked(Vector2(440, 210), dress_hit)
	check(menu.is_open and menu._ticket.status.is_empty() and (menu._ticket.get("dyes", []) as Array).size() >= 2, "full pockets never block wearable ticket and legal dyes are listed")
	var dress_node = stage.get_furniture_node(dress)
	var dye_cb: Callable = menu._ticket.get("on_dye_select", Callable()) as Callable
	if dye_cb.is_valid():
		dye_cb.call(4)
		check(int(menu._ticket.get("selected_dye", -1)) == 4 and int(menu.ticket_action().get("dye", -1)) == 4 and int(dress_node.get_meta("shop_fixture_dye", -1)) == 4, "clicking dye bean live-recolors 3D showroom mannequin & ticket")
		dye_cb.call(0)
	confirm_ticket()
	k.pockets.slots = saved_clothes_pockets
	check(k.player_actor.current_anchor_pos == fitting_origin and not k.player_controller.is_moving() and k.closet.owns("dress_whale", 0) and k.closet.equipped.outfit == "dress_whale" and String(k.closet.equipped.get("bottom", "")) == prev_bottom_before_top and k.pockets.count_item("dress_whale") == 0, "buying split upper top keeps equipped bottom intact & goes straight into closet")
	check(not k.villagers.cabin.stock.has("dress_whale") and stage.get_furniture_node(dress) == null, "purchased 3D mannequin clears from showroom floor")
	var before_preview := k.closet.to_dict().duplicate(true)
	var beret_uid: String = k.villagers.cabin.stock.beret_clover
	check(stage.get_furniture_entry(beret_uid).get("fixture") == "accessory_stand" and stage.get_furniture_node(beret_uid) != null, "accessories stand as physical 3D plinths in showroom")
	var hat_hit := {"ok": true, "indoor": true, "pos": stage.get_furniture_entry(beret_uid).world_pos}
	k._on_world_left_clicked(Vector2(360, 220), hat_hit)
	check(menu.is_open and String(menu._ticket.get("slot_badge", "")) == "帽饰" and menu._ticket.get("views", []).size() == 3 and not menu._ticket.has("footprint") and (menu._ticket.get("dyes", []) as Array).size() >= 2, "3D accessory stand opens spot ticket with 帽饰 badge, 3 views & dye beans")
	var hat_dye_cb: Callable = menu._ticket.get("on_dye_select", Callable()) as Callable
	if hat_dye_cb.is_valid():
		hat_dye_cb.call(3)
		check(int(stage.get_furniture_node(beret_uid).get_meta("shop_fixture_dye", -1)) == 3, "clicking dye bean live-recolors 3D accessory stand in showroom")
	menu.close_menu()
	var tray: IsleCabinShelfTray = k.ui_root.cabin_shelf_tray
	check(k.closet.to_dict() == before_preview, "inspecting & recoloring 3D accessory stand leaves player closet unchanged")
	var worn := k.closet.apply_to_recipe(k._get_player_base_recipe(), k.designs)
	for i in 3:
		var actual := CabinUi.Closet.Maker.new().render(worn, [0, 2, 3][i])
		check(fitting[i].get_image().get_data() == actual.get_data(), "mannequin preview matches worn pose " + str(i))
	# Red-curtain fitting room (booth): wetsuit block + walk-to-enter full-store multi-slot dye checkout!
	k.closet.grant_garment("wetsuit_stripe", 0)
	k.closet.equip_garment("outfit", "wetsuit_stripe", 0)
	interact_at(stage.get_furniture_entry("booth").world_pos)
	check(not k.ui_root.is_modal_open("tailor_modal"), "wetsuit blocks entering boutique fitting room")
	k.closet.equip_garment_smart("outfit", "dress_whale", 0)
	interact_at(stage.get_furniture_entry("booth").world_pos)
	var fit_modal: IsleTailorModal = k.ui_root.tailor_modal
	check(fit_modal != null and fit_modal.is_open and fit_modal.mode == "boutique_fitting" and fit_modal._tab_id == "all" and fit_modal._items_for_tab().size() == 13, "clicking red-curtain booth opens boutique_fitting on 'all' tab showing all 13 remaining showroom items")
	var coat_uid_pre: String = String(k.villagers.cabin.stock.get("coat_check", ""))
	var bells_fit_pre: int = k.wallet.pocket_bells
	fit_modal.select_garment_in_draft("outfit", "canvas_dress", 0)
	fit_modal.select_garment_in_draft("outfit", "coat_check", 4)
	fit_modal.select_garment_in_draft("hat", "beret_clover", 3)
	check(fit_modal.get_fitting_cart().size() == 2 and String(fit_modal._draft_eq.get("bottom", "")) != "", "fitting room builds multi-slot dyed cart and smart-restores bottom after full dress")
	k.save_store._test_fail_before_rename = true
	fit_modal._trigger_boutique_checkout(false)
	k.save_store._test_fail_before_rename = false
	check(k.wallet.pocket_bells == bells_fit_pre and k.villagers.cabin.stock.has("coat_check") and not k.closet.owns("coat_check", 4), "fault-injected boutique fitting checkout rolls back wallet, stock, and closet atomically")
	fit_modal._trigger_boutique_checkout(false) # Store in closet without overwriting worn dress_whale
	check(not fit_modal.is_open and not coat_uid_pre.is_empty() and not k.villagers.cabin.stock.has("coat_check") and k.closet.owns("coat_check", 4) and k.closet.owns("beret_clover", 3) and k.closet.equipped.outfit == "dress_whale" and k.wallet.pocket_bells < bells_fit_pre, "boutique fitting batch checkout stores dyed garments in closet and removes sold showroom mannequin")
	var tee_uid: String = k.villagers.cabin.stock.canvas_tee
	k._on_world_left_clicked(Vector2(350, 316), {"ok": true, "indoor": true, "pos": stage.get_furniture_entry(tee_uid).world_pos})
	k.hero_life.tick(k, 1.1)
	hero = login("clover", 3)
	var tee := {"item_id": "canvas_tee", "stock_id": tee_uid}
	var blocked := submit(hero, "buy_display", tee, "preview_priority")
	check(blocked.get("reason") == "player_priority_active" and menu.is_open and not k.pockets.count_item("canvas_tee"), "agent respects player preview", blocked)
	k.villagers.cabin.stock.erase("canvas_tee")
	CabinUi.refresh(k)
	confirm_ticket()
	check(menu.is_open and menu._ticket.status == "已售罄" and k.pockets.count_item("canvas_tee") == 0, "stock update invalidates an open ticket")
	menu.close_menu()
	k.villagers.cabin.stock.canvas_tee = tee_uid
	CabinUi.refresh(k)
	through("main")
	through("right")
	check_displays(0)
	check(stage.get_room_items().filter(func(it): return not bool(it.get("decor", false))).size() == 6 and stage.get_furniture_node(k.villagers.cabin.stock.seed_rose_red) == null, "no loose accessories")
	for department in ["tools", "crops"]:
		interact_at(stage.get_furniture_entry(department).world_pos)
		check(tray.is_open and tray.department == department and tray.entries.size() == 8 and tray.entries[0].id == k.villagers.cabin.rooms[department][0], "separate cabinet " + department)
		tray.close_tray()
	interact_at(stage.get_furniture_entry("cabinet").world_pos)
	check(tray.is_open and tray.department == "garden" and tray.entries.size() == 8, "garden cabinet")
	var rose_idx := -1
	for i in range(tray.entries.size()):
		if tray.entries[i].id == "seed_rose_red":
			rose_idx = i
			break
	check(rose_idx >= 0, "rose seed on garden shelf")
	tray.selected_index = rose_idx
	tray._trigger_buy_selected()
	check(k.pockets.count_item("seed_rose_red") == 1 and not k.villagers.cabin.stock.has("seed_rose_red") and tray.entries[rose_idx].sold, "seed purchased from cabinet")
	tray.close_tray()
	through("main")
	through("upstairs")
	check_displays(0)
	check(stage.get_room_items().size() >= 7, "partner upstairs living quarters furnished")
	through("main")
	var exit_pos: Vector2 = stage.current_mask_info.exit_rect.get_center()
	interact_at(Vector3(exit_pos.x, 0, exit_pos.y))
	check(not stage.is_active, "leave by front door")
	balance = k.wallet.pocket_bells
	var procurement := submit(manager, "order_display", {"item_id": chair, "quantity": 2}, "replace")
	check(procurement.ok, "manager orders replacement", procurement)
	CabinUi.list_items(k, false)
	check(ledger.is_open and ledger.active_tab == "catalog" and not k.ui_root.dialogue.is_open and not ledger.catalog_entries.is_empty(), "catalog opens in ledger drawer without dialogue trap")
	var chair_cat_idx := 0
	for ci in range(ledger.catalog_entries.size()):
		if ledger.catalog_entries[ci].id == chair:
			chair_cat_idx = ci
			break
	ledger._selected_catalog_idx = chair_cat_idx
	ledger._compute_layout()
	var cat_click := InputEventMouseButton.new()
	cat_click.button_index = MOUSE_BUTTON_LEFT
	cat_click.pressed = true
	cat_click.position = ledger._cta_rect.get_center()
	ledger._gui_input(cat_click)
	ledger.close_modal()
	check(k.villagers.cabin.orders.size() == 1 and k.wallet.pocket_bells == balance - 1440, "catalog uses empty display and charges once")
	k.pockets.add_item("tree_branch", 1)
	var pre_sell_bells := k.wallet.pocket_bells
	var branch_quote := CabinUi.Shop.quote_single_unit_sell({"id": "tree_branch", "qty": 1}, k.db, k.onboarding.native_fruit)
	CabinUi.list_items(k, true)
	check(ledger.is_open and ledger.active_tab == "sell" and not k.ui_root.dialogue.is_open, "sell opens in ledger drawer without dialogue trap")
	select_sale_item(ledger, "tree_branch")
	click_ledger(ledger, ledger._cta_rect)
	ledger.close_modal()
	check(k.pockets.count_item("tree_branch") == 0 and k.wallet.pocket_bells == pre_sell_bells + branch_quote, "sell tab batch sells selected pocket slot")
	await check_partial_sale(ledger)
	k.hero_life.tick(k, 1.1) # End the player priority interval after the last display click.
	check(not submit(manager, "buy_display", tee, "wrong").ok, "manager cannot spend hero funds")
	check(submit(hero, "buy_display", tee, "remote").get("reason") == "wrong_shop_room", "cannot shop from outside")
	CabinUi.enter(k)
	check(submit(hero, "buy_display", tee, "wrong_room").get("required_room") == "clothes", "clothes belong in the fitting room")
	check(k.switch_interior_room("clothes").ok, "enter clothing room")
	var bought := submit(hero, "buy_display", tee, "shirt")
	check(bought.ok and submit(hero, "buy_display", tee, "shirt").get("replayed", false) and k.pockets.count_item("canvas_tee") == 1, "agent can buy clothing once", bought)
	check(k.switch_interior_room("main").ok, "return to counter")
	for i in k.pockets.capacity:
		var item := k.pockets.get_slot(i)
		if item.get("id") == "canvas_tee":
			k._on_pocket_action("wear_garment", i, {})
			check(k.closet.equipped.outfit == "canvas_tee", "wear purchased clothing", k.closet.equipped)
		if item.get("id") == chair:
			check(item.meta.stock_id == uid, "display provenance")
			k._on_pocket_action("toggle_lock", i, {})
			var sale := submit(hero, "sell_pocket", {"slot": i, "item": k.pockets.get_slot(i)}, "protected")
			check(sale.get("reason") == "protected" and k.pockets.count_item(chair) == 1, "protect locked item", sale)
	balance = k.wallet.pocket_bells
	k.queue_free()
	await process_frame
	k = Kernel.new()
	root.add_child(k)
	args[2] = "--isle-sim-utc=1781748000"
	var loaded := k.boot(null, args, path)
	check(loaded.ok and k.tile_map.is_lake() and k.db.get_npc_name("starter_uchi") == "青禾" and k.villagers.document("clover").text == "喜欢果树" and k.world_props.get_npc_actor("starter_uchi").character_spec.name == "青禾", "lake and profiles reload", loaded)
	var reloaded := k.villagers.cabin
	check(k.wallet.pocket_bells == balance and reloaded.orders.is_empty() and reloaded.inbound.is_empty() and reloaded.warehouse.values().count(chair) == 2 and not reloaded.stock.has(chair) and not reloaded.stock.has("canvas_tee"), "reopen only settles pending orders")
	var parcels := k.mailbox.letters.filter(func(l): return l.attachment.get("item_id") == chair)
	check(parcels.size() == 1 and parcels[0].attachment.meta.stock_id != uid, "exactly one customer parcel")
	if not parcels.is_empty():
		var parcel: Dictionary = parcels.front()
		var claimed := k.mailbox.claim_attachment(parcel.id, k.pockets, k.wallet)
		check(claimed.ok and k.pockets.count_item(chair) == 2 and not k.mailbox.claim_attachment(parcel.id, k.pockets, k.wallet).ok, "parcel only claimed once")
	var stored := reloaded.catalog_uid(chair)
	check(not stored.is_empty() and not reloaded.buy(k, chair, stored).ok, "stored unit requires catalog")
	CabinUi.trade(k, {"id": chair, "uid": stored, "catalog": true})
	var backfill := reloaded.catalog_uid(chair)
	check(k.pockets.count_item(chair) == 3 and k.wallet.pocket_bells == balance - 1440 and backfill != stored and not backfill.is_empty(), "catalog consumes exactly one stored unit")
	k._manage_cabin()
	check(reloaded.stock.get(chair) == backfill and not reloaded.warehouse.has(backfill) and reloaded.inbound.has("canvas_tee"), "active manager fills vacancies then orders")
	var current_rooms := reloaded.rooms.duplicate(true)
	var shipping := reloaded.boat_free()
	login("starter_uchi", 4)
	var sale_id := "seed_mum_red"
	CabinUi.trade(k, {"id": sale_id, "uid": reloaded.stock[sale_id]})
	k._manage_cabin()
	check(not reloaded.stock.has(sale_id) and not reloaded.inbound.has(sale_id), "manager agent owns procurement")
	k.resident_gateway.revoke_resident("starter_uchi")
	k._manage_cabin()
	check(reloaded.rooms == current_rooms and reloaded.inbound.has(sale_id) and reloaded.boat_free() == shipping - 1, "same-day handoff orders missing unit without rerolling")
	await _check_watering()
	_check_step1_pipelines()
	## R2-N: an unplanned micro-excursion that is ALREADY UNDER WAY keeps its execution intent when
	## an Agent lease arrives mid-walk: it drains to natural completion (arriving as
	## `micro_stroll`) and the loser of the handoff never starts a NEW autonomous walk afterwards.
	if k.is_interior_active():
		k.hero_life.interrupt(k)
		k.exit_interior()
	k._stand_up_if_seated(true)
	k.player_controller.cancel_click_walk(true)
	k.resident_gateway.revoke_resident("clover")
	k.resident_gateway.revoke_resident("starter_uchi")
	k.hero_life.interrupt(k)
	var micro_started := k.hero_life.try_start_outdoor_micro_excursion(k)
	check(micro_started and k.hero_life.walking and k.player_controller.is_moving(), "an unplanned micro-excursion starts locally", k.hero_life.activity)
	if micro_started:
		var hero_r2n := login("clover", 9)
		check(k.autonomy.get_owner("clover") == "agent", "agent owns clover during the preserved micro-excursion")
		check(k.hero_life.walking and k.player_controller.is_moving(), "agent lease preserves the in-flight micro-excursion walk")
		var r2n_drain := 0
		while k.player_controller.is_moving() and r2n_drain < 6000:
			k.player_controller._process(1.0 / 60.0)
			r2n_drain += 1
		check(not k.player_controller.is_moving(), "preserved micro-excursion drains to natural completion under an Agent lease", r2n_drain)
		check(k.hero_life.activity == "micro_stroll", "micro-excursion arrival is preserved across the Agent lease", k.hero_life.activity)
		check(not k.hero_life.walking, "a preserved micro-excursion does not restart under an Agent lease")
		k.hero_life.tick(k, 255.0)
		check(not k.hero_life.walking and not k.player_controller.is_moving(), "no new autonomous walk starts while the Agent lease is held")
		k.hero_life.interrupt(k)
		check(not k.player_controller.is_busy_with_action(), "no orphaned pending action after the preserved arrival")
	k.queue_free()
	await process_frame
	print("[SUMMARY] household passed=%d failed=%d" % [passed, failed])
	quit(0 if failed == 0 else 1)


func _check_watering() -> void:
	for i in 10:
		if not k.is_currently_raining():
			break
		k.clock.sim_now_utc_override += 86400
		k.check_and_apply_day_rollover()
	var cell := k.get_player_cell()
	var planted := {}
	for delta in [Vector2i.DOWN, Vector2i.RIGHT, Vector2i.UP, Vector2i.LEFT]:
		planted = k.farming.plant_crop_at("start_tomato", cell + delta, k.tile_map, k.db, k.session.world_seed, k.clock.get_current_day_key())
		if planted.ok:
			break
	check(planted.get("ok", false), "dry crop near home", planted)
	if not planted.ok:
		return
	var before := k.wallet.pocket_bells
	var supply := k.session.commit_op("clover", "local_work", func() -> Dictionary:
		return k.hero_life.work(k, planted.placement_id, true)
	)
	check(supply.ok and k.wallet.pocket_bells == before - 800 and k.pockets.count_item("tool_flimsy_watering_can") == 1, "buy missing can for dry crop", supply)
	check(not k.hero_life.work(k, planted.placement_id, true).ok and k.wallet.pocket_bells == before - 800, "no second watering purchase")


func _check_shop_days() -> void:
	var shop := CabinUi.Cabin.new()
	shop.open_for_business(100)
	check(shop.supply.size() == 236 and shop.supply.keys().all(func(id): return k.db.has_item(id) and k.db.get_item(id).buy_price > 0), "all 236 suppliers (including 10 landscape pieces and 4 shrubs) have purchase prices", shop.supply.size())
	shop.manage(100, 42)
	var first := shop.to_dict()
	shop.manage(100, 777)
	check(first == shop.to_dict() and shop.rooms == shop.initial and shop.incoming_units() == 5, "stable opening day")
	var clone := CabinUi.Cabin.new()
	clone.from_dict(JSON.parse_string(JSON.stringify(first)))
	var reached := {}
	var stable := true
	var clear := true
	for day in range(101, 132):
		for c in [shop, clone]:
			c.deliver(day, k.mailbox, k.db)
			c.manage(day, 42)
		var today := shop.to_dict()
		shop.manage(day - 1, 99)
		stable = (stable and shop.valid() and shop.stock.size() == 58
			and shop.serial == shop.stock.size() + shop.warehouse.size() and today == shop.to_dict()
			and shop.rooms == clone.rooms and shop.stock == clone.stock
			and shop.rooms.tools == shop.initial.tools)
		for id in shop.stock:
			reached[id] = true
		for r_chk in ["main", "left", "clothes"]:
			var occupied: Array[Rect2i] = []
			for item in shop.room_items(r_chk):
				var rect := Rect2i(Vector2i(item.x2, item.z2), CabinUi.Layout.get_item_footprint(item.id, k.db))
				for other in occupied:
					clear = clear and not rect.intersects(other)
				occupied.append(rect)
	check(stable and reached.size() == shop.supply.size(), "31 days deterministic, all products seen, fixed essentials, no duplication", reached.size())
	check(clear, "rotating furniture clears other displays and checkout")
	var cap := CabinUi.Cabin.new()
	var legacy := {"layout_version": 2, "serial": cap.serial, "stock": cap.stock, "orders": [], "known": [], "inbound": {}}
	cap.from_dict(legacy)
	check(cap.valid() and cap.warehouse.is_empty() and cap.stock == legacy.stock, "migrate v2 without extra goods")
	check(cap.request_stock("canvas_tee", 1, 24).ok and cap.request_stock("coat_post", 1).get("reason") == "boat_full" and cap.warehouse.is_empty(), "24 boat slots by unit")
	cap.deliver(2, k.mailbox, k.db)
	for fill_d in range(2, 10):
		var step_q := mini(CabinUi.Cabin.BOAT_CAPACITY, cap.storage_free())
		if step_q <= 0:
			break
		check(cap.request_stock("coat_post", fill_d, step_q).ok, "fill warehouse batch day %d" % fill_d)
		if cap.storage_free() > 0:
			cap.deliver(fill_d + 1, k.mailbox, k.db)
	check(cap.storage_free() == 0 and cap.request_stock("canvas_tee", 11, 1).get("reason") == "warehouse_full" and cap.valid(), "reserve space before dispatch")
	var shirts := cap.stock.duplicate()
	check(cap.arrange("clothes", 0, shirts.canvas_tee, "", 2).get("reason") == "warehouse_full", "no putting away a shirt in reserved space")
	check(cap.arrange("clothes", 0, shirts.canvas_tee, shirts.canvas_dress, 2).ok and cap.rooms.clothes[1] == "canvas_tee" and cap.stock == shirts and cap.valid(), "swap two displays at full capacity")
	var mixed := CabinUi.Cabin.new()
	mixed.known.append("canvas_tee")
	mixed.orders.append({"id": "canvas_tee", "uid": mixed._issue(), "due": 2})
	check(mixed.request_stock("canvas_tee", 1, 24).get("reason") == "boat_full" and mixed.request_stock("canvas_tee", 1, 23).ok and mixed.boat_free() == 0 and mixed.valid(), "one paid parcel leaves 23 procurement slots")
	var bad: Dictionary = first.duplicate(true)
	bad.warehouse[first.stock.canvas_tee] = "canvas_tee"
	clone.from_dict(bad)
	check(not clone.valid(), "reject duplicated inventory identity")
	bad = first.duplicate(true)
	bad.rooms.furniture[0] = "canvas_tee"
	clone.from_dict(bad)
	check(not clone.valid(), "reject incompatible fixtures")
	bad = first.duplicate(true)
	bad.quantities[bad.inbound.keys()[0]] = 0.5
	clone.from_dict(bad)
	check(not clone.valid(), "reject partial shipment units")


func _check_lake_refresh() -> void:
	# Settle the same day as check-in, including ground drops and the glow spot.
	var fresh := Map.new()
	Generator.generate_island(fresh, 20261228, 0, "north", "松湖", true)
	var clock := Daily.IsleClockScript.new()
	clock.initialize_fresh("north", 1781488800)
	var day := clock.get_current_day_key()
	var opening := {"current_day_key": day, "delta_days": 0, "sim_day_keys": [day]}
	var flora := Trees.new()
	flora.setup(k.db, fresh, null, null, null, null)
	var summary := Daily.apply_rollover_days(clock, fresh, flora, null, k.db, 20261228, opening, IsleRocksAndDig.new(), SkyGifts.new(), k.diy)
	check(summary.branches_added > 0 and fresh.placements.has("glow_d%d" % day), "settle first-day branches and glow spot")
	check(fresh.can_place_footprint(33, 35, 8, 8) and fresh.can_place_footprint(53, 30, 8, 8) and fresh.can_place_footprint(43, 17, 16, 12), "first-day lake settlement keeps both yards and meadow clear")

	var tm := Map.new()
	Generator.generate_island(tm, 20261221, 0, "north", "松湖", true, {"land_scale": "small", "relief": "flat"})
	var cache := Daily._build_rollover_cache(tm)
	var low_glade := false
	for c: Vector2i in cache.glade_cells:
		if tm.get_height(c.x, c.y) == 1 and not cache.shore_cells.has(c):
			low_glade = true
			break
	check(low_glade, "flat inland grass can grow wild berries")
	var outside := false
	for c: Vector2i in cache.shore_cells:
		if c.x < 12 or c.x >= 100 or c.y < 18:
			outside = true
			break
	check(outside, "include outer coves and northern island shores")
	var copy := Map.new()
	copy.import_state(tm.export_state())
	for m: Map in [tm, copy]:
		var trees := Trees.new()
		trees.setup(k.db, m, null, null, null, null)
		Daily._replenish_lake_forage(m, trees, k.db, 20261221, 20602, false, "summer", cache if m == tm else {})
	check(tm.placements == copy.placements, "cached and direct lake replenishment agree")

	# Recreate a full quota stranded on isolated shores in an older save.
	var lake := Map.new()
	Generator.generate_island(lake, 20261221, 0, "north", "松湖", true, {"land_scale": "mini", "relief": "flat"})
	var nav := Nav.new()
	nav.setup(lake)
	var dock := lake.get_airport_tile()
	var drops := Trees.new()
	drops.setup(k.db, lake, null, null, null, null)
	for p: Dictionary in lake.placements.values():
		if p.kind == "lake_forage":
			lake.remove_placement(p.id)
	var old_ids := []
	var player_drop := {}
	for c: Vector2i in Daily._build_rollover_cache(lake).shore_cells:
		if nav.are_cells_connected(dock, c, true) or not lake.get_any_placement_at(c.x, c.y).is_empty():
			continue
		if player_drop.is_empty():
			player_drop = drops.spawn_ground_item(c.x, c.y, "forage_driftwood").duplicate(true)
			continue
		var old := drops.spawn_ground_item(c.x, c.y, "forage_driftwood", 1, "lake_forage")
		if not old.is_empty():
			old_ids.append(old.id)
		if old_ids.size() == Daily.MAX_LAKE_FORAGE_RAIN:
			break
	check(old_ids.size() == Daily.MAX_LAKE_FORAGE_RAIN and not player_drop.is_empty(), "reproduce full unreachable lake quota")
	for harvest_day in 5:
		Daily._replenish_lake_forage(lake, drops, k.db, 20261221, 20602 + harvest_day, true)
		var reachable := 0
		for p: Dictionary in lake.placements.values():
			if p.kind != "lake_forage":
				continue
			if nav.find_path_cells(dock, Vector2i(p.cx, p.cz), true, false, Map.WIDTH * Map.HEIGHT).ok:
				reachable += 1
			if harvest_day == 0:
				check(old_ids.has(p.id) and p.item_id == "forage_driftwood", "preserve old forage identity")
			lake.remove_placement(p.id)
		check(reachable == Daily.MAX_LAKE_FORAGE_RAIN, "reachable lake harvest day %d" % harvest_day, reachable)
	check(lake.placements.get(player_drop.get("id", "")) == player_drop, "leave player drops untouched")


func _check_island_refresh() -> void:
	var tm := Map.new()
	Generator.generate_island(tm, 18, 3, "north", "星洲", false, {"land_scale": "mini"})
	var clock := Daily.IsleClockScript.new()
	clock.initialize_fresh("north", 1781488800)
	var day := clock.get_current_day_key()
	var flora := Trees.new()
	flora.setup(k.db, tm, null, null, null, null)
	var sky := SkyGifts.new()
	var opening := {"current_day_key": day, "delta_days": 0, "sim_day_keys": [day]}
	var summary := Daily.apply_rollover_days(clock, tm, flora, null, k.db, 18, opening, IsleRocksAndDig.new(), sky, k.diy)
	for x in [50, 58]:
		check(Onboarding.can_pitch_tent_at(tm, x, tm.get_plaza_origin().y + 7), "keep island plots clear at check-in")
	var nav := Nav.new()
	nav.setup(tm)
	var dock := tm.get_airport_tile()
	check(summary.shells_added == Daily.MAX_BEACH_SHELLS, "full first island shell quota")
	for p: Dictionary in tm.placements.values():
		if p.kind == "shell":
			check(nav.are_cells_connected(dock, Vector2i(p.cx, p.cz)), "walk to first-day shell")
	for offset in 7:
		var result := sky.spawn_daily_bottle(tm, k.diy, k.db, 18, day + offset)
		var bottle: Dictionary = tm.placements.get(sky.bottle_placement_id, {})
		check(result.ok and not bottle.is_empty() and nav.find_path_cells(dock, Vector2i(bottle.cx, bottle.cz)).ok, "walk to island bottle %d" % offset)

	# Isolate one shell on a sandbar while the quota is full. The neighboring
	# player drop must remain there when natural shells return to accessible sand.
	tm.set_ground(10, 10, Map.Ground.BEACH)
	tm.set_ground(11, 10, Map.Ground.BEACH)
	var lost := {}
	for p: Dictionary in tm.placements.values():
		if p.kind == "shell":
			lost = p.duplicate()
			break
	if lost.is_empty():
		check(false, "shell available for sandbar test")
		return
	lost.cx = 10
	lost.cz = 10
	var dropped := flora.spawn_ground_item(11, 10, lost.item_id)
	check(tm.update_placement(lost.id, lost) and not dropped.is_empty() and not nav.are_cells_connected(dock, Vector2i(10, 10), true, true), "isolate shell and player drop")
	var added := Daily._replenish_shells(tm, flora, k.db, 18, day + 7)
	var recovered: Dictionary = tm.placements[lost.id]
	check(added == 0 and recovered.item_id == lost.item_id and nav.are_cells_connected(dock, Vector2i(recovered.cx, recovered.cz), true, true), "recover natural shell without exceeding quota")
	check(tm.get_ground_placement_at(11, 10).get("id") == dropped.get("id"), "preserve player shell drop")


func _check_step1_pipelines() -> void:
	_check_island_refresh()
	_check_lake_refresh()
	# 1. Lake District daily recipe bottle spawns on walkable shore across all six lake layouts
	for li in 6:
		var lmap := Map.new()
		Generator.generate_island(lmap, 20261221 + li, li, "north", "松湖", true)
		var lnav := Nav.new()
		lnav.setup(lmap)
		var bres := k.sky_gifts.spawn_daily_bottle(lmap, k.diy, k.db, 20261221 + li, 300 + li)
		var bcell: Vector2i = bres.get("cell", Vector2i(-1, -1))
		var bpath := lnav.find_path_cells(lmap.get_plaza_origin() + Vector2i(2, 4), bcell)
		check(bool(bres.get("ok", false)) and bpath.ok, "lake %d daily recipe bottle walkable" % li, bres)
		var plaza := lmap.get_plaza_origin() + Vector2i(2, 4)
		check(lmap.add_placement({"id": "lamp", "kind": "furniture", "item_id": "furn_wood_streetlamp", "cx": plaza.x, "cz": plaza.y, "blocking": true}), "furnish plaza %d" % li)
		var next := SkyGifts.new().spawn_daily_bottle(lmap, k.diy, k.db, 20261221 + li, 400 + li)
		check(next.ok and lnav.find_path_cells(lmap.get_airport_tile(), next.cell).ok, "lake %d bottle with furnished plaza" % li, next)
	# 2. Vinyl record registration & home jukebox track switching
	var rec_add := k.pockets.add_item("music_song_01", 1)
	var rec_slot := -1
	for rsi in k.pockets.capacity:
		if String(k.pockets.get_slot(rsi).get("id", "")) == "music_song_01":
			rec_slot = rsi
			break
	check(bool(rec_add.get("ok", false)) and rec_slot >= 0, "add vinyl record to pockets")
	var reg_r := k.register_jukebox_record_op(rec_slot)
	check(bool(reg_r.get("ok", false)) and k.concert.jukebox_tracks.has("song_01"), "register vinyl record track", reg_r)
	var play_r := k.play_jukebox_song_op("song_01")
	check(bool(play_r.get("ok", false)) and k.concert.active_indoor_song_id == "song_01", "play registered vinyl track", play_r)
	# Enter player tent/house with a placed Gyroid and verify 4-voice ValleyMidiSequencer + step_16_pulsed Gyroid sync!
	k.home.rooms["main"]["items"].append({"uid": "test_gyr_sync", "id": "gyroid_bassboom", "x2": 0, "z2": 0, "rot": 0, "meta": {}})
	k.interior_stage.is_active = true
	k.interior_stage.site_id = "home:player"
	k.interior_stage.room_id = "main"
	k._indoor_jukebox_step = 0
	k._tick_indoor_jukebox_audio(1.2)
	check(
		k._indoor_jukebox_midi != null and k._indoor_jukebox_midi.is_playing
		and k._indoor_jukebox_id == "song_01" and k._indoor_jukebox_step >= 4,
		"home jukebox drives 4-voice ValleyMidiSequencer and step_16_pulsed gyroid beats",
		k._indoor_jukebox_step
	)
	k.interior_stage.is_active = false
	k._tick_indoor_jukebox_audio(0.1)
	check(not k._indoor_jukebox_midi.is_playing, "leaving home cleanly stops indoor vinyl MIDI voices")
	# Verify cross-room doorway LPF muffle when speaker is in 'main' and resident walks to 'left'
	k.home.rooms["main"]["items"].append({"uid": "test_rec_pl", "id": "furn_record_player", "x2": -4, "z2": -4, "rot": 0, "meta": {}})
	k.home.rooms["left"] = {"theme": "oak_warm", "floor_pattern": -1, "wallpaper": "warm_plaster", "flooring": "oak", "items": []}
	k.interior_stage.is_active = true
	k.interior_stage.site_id = "home:player"
	k.interior_stage.room_id = "main"
	k._tick_indoor_jukebox_audio(0.1)
	check(not k._indoor_jukebox_muffled and is_equal_approx(k._indoor_jukebox_midi.master_volume_db, -4.5), "direct clarity in room with record player")
	k.interior_stage.room_id = "left"
	k._tick_indoor_jukebox_audio(0.1)
	check(k._indoor_jukebox_muffled and is_equal_approx(k._indoor_jukebox_midi.master_volume_db, -8.0), "doorway muffle in adjacent room without speaker")
	k.interior_stage.is_active = false
	k._tick_indoor_jukebox_audio(0.1)
	check(not k._indoor_jukebox_muffled, "exiting house resets doorway muffle on Music bus")
	k.home.rooms["main"]["items"].pop_back()
	k.home.rooms["main"]["items"].pop_back()

	# Verify vinyl price ticket shows genre, BPM & 已收录 status
	k.villagers.cabin.stock["music_song_01"] = "cabin_test_rec"
	var rec_tkt := CabinUi.ticket(k, {"id": "music_song_01", "uid": "cabin_test_rec"})
	check("海岛民谣" in String(rec_tkt.get("dimensions", "")) and "已收录" in String(rec_tkt.get("dimensions", "")), "vinyl ticket shows genre, BPM and registered status", rec_tkt)
	k.villagers.cabin.stock.erase("music_song_01")

	# Verify 14-item jukebox menu in IsleDialogueBox at 540x360 has >=24px keycaps and zero overlap with dialogue box!
	for s_i in range(2, 13):
		var sid_x := "song_%02d" % s_i
		if not k.concert.jukebox_tracks.has(sid_x):
			k.concert.jukebox_tracks.append(sid_x)
	k.ui_root.dialogue.size = Vector2(540, 360)
	k._open_home_jukebox_picker("furn_record_player")
	k.ui_root.dialogue.finish_reveal_immediately()
	k.ui_root.dialogue.compute_choice_layout()
	var dbox := k.ui_root.dialogue
	var panel_clear := dbox._choices_panel_rect.end.y <= dbox._box_rect.position.y
	var min_key_ok := dbox._choice_rects.size() >= 3 and dbox._choice_rects[0].size.y >= 24.0
	var scrolled_ok := dbox._scroll_choices_by(4) and dbox._choice_scroll == 4
	check(panel_clear and min_key_ok and scrolled_ok, "14-choice jukebox menu fits 540x360 with >=24px keycaps and clean scrolling", {
		"panel_end_y": dbox._choices_panel_rect.end.y, "box_top_y": dbox._box_rect.position.y,
		"key_h": dbox._choice_rects[0].size.y if not dbox._choice_rects.is_empty() else 0.0,
	})
	k.ui_root.close_all_modals()

	var stop_r := k.play_jukebox_song_op("")
	check(bool(stop_r.get("ok", false)) and k.concert.active_indoor_song_id.is_empty(), "stop home jukebox playback", stop_r)
