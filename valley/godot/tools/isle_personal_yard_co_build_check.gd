extends "res://tools/isle_household_check.gd"

const Yard = preload("res://scripts/isle/world/isle_personal_yard.gd")
const Actions = preload("res://scripts/isle/agents/isle_yard_actions.gd")
const Radar = preload("res://scripts/isle/ui/isle_map_modal.gd")
const PARTNER := "starter_uchi"


func _run() -> void:
	var path := OS.get_user_data_dir().path_join("yard_%d" % Time.get_ticks_usec())
	k = Kernel.new()
	root.add_child(k)
	check(k.boot(null, PackedStringArray(["--isle-slot=yard", "--isle-seed=20260404", "--isle-sim-utc=1781488800", "--no-resident-gateway"]), path).ok, "isolated boot")
	k.player_controller.set_process(false)
	k._on_checkin_completed("小满", "clover", "north", 1)
	k.ui_root.dialogue.close_dialogue()
	var tm := k.tile_map
	var po := tm.get_plaza_origin()
	if k.villagers.cabin_pending:
		check(k._do_place_partner_cabin(tm.get_plaza_cabin_cell()).ok, "plaza cabin")
	check(Yard.derive(tm).partner.cells.is_empty(), "no private land on plaza")
	# A deterministic meadow north of the plaza keeps the actual nav and
	# gateway live, independent of random foliage and generated coastlines.
	var h := po - Vector2i(6, 11)
	var b := h + Vector2i(6, 0)
	for x in range(h.x - 4, h.x + 22):
		for z in range(h.y - 3, po.y):
			var p := tm.get_any_placement_at(x, z)
			if not p.is_empty() and not Map.is_building_placement_kind(p.kind):
				tm.remove_placement(p.id)
			tm.set_ground(x, z, Map.Ground.GRASS)
			tm.set_height(x, z, 1)
			tm.set_path(x, z, Map.PathKind.NONE)
	k.tile_nav.setup(tm)
	check(k._do_pitch_tent(h), "hero tent")
	check(k._do_place_partner_cabin(b, true).ok, "grass cabin")
	k.ui_root.close_all_modals(true)
	k.teleport_player_to_cell(po + Vector2i(2, 4))
	var ys := Yard.derive(tm)
	check(ys.hero.bounds.size == Vector2i(7, 7) and ys.partner.bounds.size == Vector2i(7, 6), "yard bounds")
	check(ys.hero.cells.has(h + Vector2i(4, 1)) and not ys.partner.cells.has(h + Vector2i(4, 1)), "equidistant cell belongs only to hero")
	check(not ys.hero.cells.has(h) and not ys.partner.cells.has(b), "houses excluded")
	var bloom := b + Vector2i(3, 0)
	var flower := k.flora_genetics.plant_flower_from_item("seed_rose_red", bloom, tm, k.db, 1)
	check(flower.ok and k._water_partner_garden(bloom) and tm.get_ground_placement_at(bloom.x, bloom.y).meta.watered_today, "autonomy waters real rose", flower)
	var veg := b + Vector2i(3, 1)
	var crop := k.farming.plant_crop_at("start_tomato", veg, tm, k.db, 2, 1)
	check(crop.ok and k._water_partner_garden(veg) and tm.get_ground_placement_at(veg.x, veg.y).meta.watered_today, "autonomy waters real tomato", crop)
	var hero := login("clover", 1)
	var partner := login(PARTNER, 2)
	var chair := "furn_wooden_chair"
	k.pockets.add_item(chair, 1)
	var slot := k.pockets.slots.find_custom(func(it): return it is Dictionary and it.get("id") == chair)
	var op := {"room":"yard:hero", "kind":"place", "cx":h.x - 2, "cz":h.y, "slot":slot, "item":chair, "rot":45}
	var cross := submit(partner, "decorate", op, "cross")
	check(cross.get("reason") == "outside_personal_yard", "cannot edit neighbor", cross)
	var outside := submit(hero, "decorate", op.merged({"cx":0}, true), "bounds")
	check(outside.get("reason") == "outside_personal_yard", "no public land", outside)
	var door := submit(hero, "decorate", op.merged({"cx":h.x+1, "cz":h.y+3}, true), "door")
	check(door.get("reason") == "blocks_doorway", "south door reserved", door)
	k.terraforming.helmet_on = true
	var busy := submit(hero, "decorate", op, "busy")
	check(busy.get("reason") == "player_decorating_busy", "construction preempts", busy)
	k.terraforming.helmet_on = false
	var proposal := submit(hero, "curate_space", {"op":"propose_yard_layout", "payload":{"ops":[op], "note":"树下小坐"}}, "draft")
	check(proposal.ok and k.pockets.count_item(chair) == 1 and tm.get_any_placement_at(op.cx, op.cz).is_empty(), "proposal non-destructive", proposal)
	var observed: Dictionary = k.resident_gateway._handle_observe("clover").isle.yards
	check(observed.hero.has("draft") and observed.partner.cells_count > 0, "observe drafts and yards")
	var bench = k.ui_root.outdoor_decor_ui
	bench.open_workbench()
	var bar = bench.get_node("YardDraftBar")
	if proposal.ok:
		check(bar.adopt.display_label == "采纳落位" and bar.close_preview.display_label == "退出预览" and bar.dismiss.display_label == "放弃草案" and bar.dismiss.tone == "danger", "draft review buttons distinguish exit vs discard")
		bar.preview("clover")
		check(is_instance_valid(bar.ghosts) and bar.ghosts.get_child_count() == 1 and bar.is_previewing() and k.pockets.count_item(chair) == 1, "3D ghost preview")
		bar.close_preview.pressed.emit()
		check(not bar.is_previewing() and not is_instance_valid(bar.ghosts) and Actions.observe(tm).hero.has("draft") and k.pockets.count_item(chair) == 1, "exit preview preserves draft non-destructively")
		bar.preview("clover")
		bench.begin_place_from_pocket(slot, chair)
		check(not bar.is_previewing() and not is_instance_valid(bar.ghosts) and Actions.observe(tm).hero.has("draft"), "manual shelf selection resets draft preview without deleting draft")
		bench._clear_selection(true)
		bar.preview("clover")
		bar.dismiss.pressed.emit()
		check(not bar.is_previewing() and not Actions.observe(tm).hero.has("draft") and k.pockets.count_item(chair) == 1, "explicit discard removes draft without debiting inventory")
		# Discard stays one click; a fixed undo window is the only safety net for multi-piece layouts.
		var buf := Actions.dismissed(k, "clover")
		check(bar.undo.visible and bar.undo.display_label == "撤销放弃" and bar.undo_timer.one_shot
			and is_equal_approx(bar.UNDO_SEC, 30.0) and is_equal_approx(bar.undo_timer.wait_time, 30.0)
			and not buf.is_empty() and String(buf.get("note", "")) == "树下小坐" and (buf.get("ops", []) as Array).size() == 1,
			"discard offers a fixed 30s undo affordance without a confirm dialog", [bar.undo_timer.wait_time, buf])
		# The buffer rides inside the save payload, so a quit-and-reopen still offers the undo.
		var reloaded := Map.new()
		reloaded.import_state(tm.export_state())
		var re_buf: Dictionary = (reloaded.landmarks.get(Actions.DISMISSED_LANDMARK, {}) as Dictionary).get("hero", {})
		check(String(re_buf.get("cid", "")) == "clover" and String(re_buf.get("note", "")) == "树下小坐" and (re_buf.get("ops", []) as Array).size() == 1,
			"discarded draft undo buffer survives a save round trip", re_buf)
		bar._undo = {}
		bar.undo_timer.stop()
		bar.reset()
		check(bar.undo.visible and is_equal_approx(bar.undo_timer.wait_time, 30.0),
			"a fresh session re-arms the undo window from the save", [bar.undo_timer.wait_time])
		bar.undo.pressed.emit()
		check(Actions.observe(tm).hero.has("draft") and k.pockets.count_item(chair) == 1 and not bar.undo.visible and bar.is_previewing() and Actions.dismissed(k, "clover").is_empty(),
			"undo restores the discarded draft non-destructively and reopens its preview")
		bar.dismiss.pressed.emit()
		check(not Actions.observe(tm).hero.has("draft") and bar.undo.visible, "a second discard is undoable again")
		var newer := submit(hero, "curate_space", {"op":"propose_yard_layout", "payload":{"ops":[op], "note":"新方案"}}, "draft_newer")
		check(newer.ok, "newer draft proposed while an undo is pending", newer)
		bar.reset()
		check(not bar.undo.visible, "a newer draft supersedes the pending undo")
		var stale := Actions.restore(k, "clover")
		check(String(stale.get("reason", "")) == "draft_exists" and String(Actions.observe(tm).hero.get("draft", {}).get("note", "")) == "新方案" and k.pockets.count_item(chair) == 1,
			"stale undo never overwrites a newer draft", stale)
		bar.reset()
		bar.preview("clover")
		bar.dismiss.pressed.emit()
		check(not Actions.observe(tm).hero.has("draft") and bar.undo.visible, "discarding the newer draft is undoable too")
		bar._on_undo_expired()
		check(not bar.undo.visible and not Actions.observe(tm).hero.has("draft") and k.pockets.count_item(chair) == 1 and Actions.dismissed(k, "clover").is_empty(),
			"expired undo drops the affordance and purges the buffer from the save")
		var aged_store: Dictionary = tm.landmarks.get_or_add(Actions.DISMISSED_LANDMARK, {})
		aged_store["hero"] = {"cid": "clover", "ops": [op], "note": "旧方案", "dismissed_unix": int(Time.get_unix_time_from_system()) - Actions.DISMISSED_MAX_AGE_SEC - 60}
		var aged := Actions.dismissed(k, "clover")
		var aged_restore := Actions.restore(k, "clover")
		aged_store.erase("hero")
		check(aged.is_empty() and String(aged_restore.get("reason", "")) == "nothing_to_undo" and not Actions.observe(tm).hero.has("draft"),
			"an aged-out undo buffer is ignored instead of resurfacing", aged_restore)
		var reproposed := submit(hero, "curate_space", {"op":"propose_yard_layout", "payload":{"ops":[op], "note":"树下小坐"}}, "draft2")
		check(reproposed.ok and Actions.observe(tm).hero.has("draft"), "re-propose after discard", reproposed)
		bar.reset()
		bar.preview("clover")
		bar.decide(true)
	bench.close_mode()
	var placed := tm.get_any_placement_at(op.cx, op.cz)
	check(placed.get("rot") == 45 and k.pockets.count_item(chair) == 0 and not Actions.observe(tm).hero.has("draft"), "adopt debits once", placed)
	if not placed.is_empty():
		var edited := placed.duplicate(true)
		edited.meta.locked = true
		tm.update_placement(placed.id, edited)
		var blocked := submit(hero, "decorate", {"kind":"stow","room":"yard:hero","uid":placed.id}, "locked")
		check(blocked.get("reason") == "item_locked", "locked chair protected", blocked)
	k.villagers.add_item_to_villager_inventory(PARTNER, chair)
	var other := submit(partner, "place_item", {"item_id":chair, "cx":b.x+4, "cz":b.y, "rot":90}, "legacy")
	check(other.ok and tm.get_any_placement_at(b.x+4, b.y).get("rot") == 90, "partner legacy placement with rotation", other)
	var moved := k._do_place_partner_cabin(b + Vector2i(8, 0), true)
	check(moved.ok and moved.get("yard", {}).get("moved", 0) >= 3 and tm.get_ground_placement_at(veg.x+8, veg.y).get("meta", {}).get("watered_today", false), "cabin relocation preserves crops", moved)
	_relocation()
	_radar()
	check(k.session.validate_all_modules().is_empty(), "valid modules", k.session.validate_all_modules())
	k.queue_free()
	await process_frame
	print("[SUMMARY] personal yard passed=%d failed=%d" % [passed, failed])
	quit(1 if failed else 0)


func _relocation() -> void:
	var tm := Map.new()
	tm.ground_arr.fill(Map.Ground.GRASS)
	tm.height_arr.fill(1)
	tm.add_placement({"id":"player_tent","kind":"player_tent","cx":25,"cz":25,"w":3,"h":3})
	tm.add_placement({"id":"desk","kind":"furniture","item_id":"furn_wooden_table","cx":23,"cz":25,"rot":90,"meta":{"locked":true}})
	tm.add_placement({"id":"cup","kind":"furniture","item_id":"camp_lantern","cx":23,"cz":25,"blocking":false,"meta":{"host_pid":"desk","surface_slot":0,"local_offset":[0,1,0]}})
	tm.add_placement({"id":"f","kind":"flower","item_id":"flower_rose_red","cx":23,"cz":26,"player_planted":true,"blocking":false,"meta":{"genes":12}})
	tm.set_ground(33, 26, Map.Ground.SEA)
	var move := k.home.renovation.relocate_home(k.home, tm, k.onboarding, Vector2i(35, 25))
	var result: Dictionary = move.get("yard", {})
	check(result.get("moved") == 2 and result.get("stored") == 1 and k.home.renovation.temp_escrow_items.back().meta.genes == 12, "water conflict preserves genes in escrow", result)
	tm.import_state(tm.export_state())
	check(tm.placements.cup.cx == 33 and tm.placements.desk.meta.locked and tm.get_ground_placement_at(33,25).is_empty(), "table + child persist without index overlap")


func _radar() -> void:
	var tm := Map.new()
	tm.add_bridge("bridge", 24, 30, "south", 4, "stone_bridge")
	tm.set_ramp(16, 16, "north")
	var bytes := Radar._pack_tile_map_rgba(tm, PackedByteArray())
	check(bytes[Map.idx(24, 33)*4] == 158 and bytes[Map.idx(25, 33)*4] < 158 and bytes[Map.idx(16,16)*4] == 255, "bridge span, rail and ramp pixels")
	k.ui_root.open_map()
	var radar: Radar = k.ui_root.map_modal
	radar.size = Vector2(540, 360)
	radar._compute_layout()
	k.camera_rig.set_follow_actor(true)
	var at := radar.radar_rect().get_center()
	radar.select_cell(at, false)
	check(radar.selection == Vector2i(56,48) and radar.is_open and k.camera_rig.follow_actor, "single click inspects")
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = true
	press.position = radar._cell_center(Vector2i.ZERO)
	radar._gui_input(press)
	check(radar.selection == Vector2i.ZERO, "first cell center selects first tile")
	var move := InputEventMouseMotion.new()
	move.button_mask = MOUSE_BUTTON_MASK_LEFT
	move.position = radar._cell_center(Vector2i(111, 95))
	radar._gui_input(move)
	check(radar.selection == Vector2i(111, 95) and radar.is_open and k.camera_rig.follow_actor, "drag inspects opposite corner without panning")
	press.pressed = false
	radar._gui_input(press)
	move.position = at
	radar._gui_input(move)
	check(radar.selection == Vector2i(111, 95), "release ends map inspection")
	radar.select_cell(at, true)
	check(not radar.is_open and not k.camera_rig.follow_actor, "double click pans")
