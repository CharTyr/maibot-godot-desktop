extends SceneTree
## Godot --headless --audio-driver Dummy --fixed-fps 30 --path valley/godot --script res://tools/camping_upgrade_check.gd -- --volatile-world
## Stage 5B Regression: 4 wild island layouts, tent site validation, enterable tent interior,
## atomic 800-coin tent->cottage upgrade preserving migrated reading progress, and save/reload persistence.

const Layouts = preload("res://scripts/valley_island_layouts.gd")

var checks: int = 0
var failures: int = 0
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


func _make_temp_slot(tag: String) -> String:
	var s := "qa_camp5b_%s_%d_%d" % [tag, OS.get_process_id(), Time.get_ticks_usec()]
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
	var game: Control = load("res://scenes/main.tscn").instantiate()
	if not slot_override.is_empty():
		game.set("startup_world_slot_override", slot_override)
	root.add_child(game)
	if game.get("autonomy_director") != null:
		game.autonomy_director.set_enabled(false)
	return game


func _free_game(game: Node) -> void:
	if game != null and is_instance_valid(game):
		game.queue_free()


func _run() -> void:
	root.size = Vector2i(1320, 828)

	# 1. All 4 wild island layouts validate cleanly and differ structurally
	var cards: Array[Dictionary] = Layouts.get_layout_cards()
	_check(cards.size() == 4, "Layouts provides 4 selectable island layout cards")
	var water_sigs: Dictionary = {}
	for c in cards:
		var lid: String = String(c.get("id", ""))
		var mgrid: Array = c.get("minimap_grid", [])
		var sc: Dictionary = Layouts.build_wild_scene_dict(lid)
		var tg: Dictionary = sc.get("terrain_grid", {})
		var waters: Array = tg.get("waters", [])
		var w_cnt: int = 0
		for wv in waters:
			if int(wv) > 0:
				w_cnt += 1
		water_sigs[w_cnt] = true
		var has_apple: bool = false
		var has_stall: bool = false
		for bv in sc.get("blocks", []):
			var bd: Dictionary = bv
			if String(bd.get("id", "")) == "tree_apple_lowpoly":
				has_apple = true
			if String(bd.get("inst_uid", "")) == "starter_shop_01":
				has_stall = true
		var refs: Array = sc.get("residents_ref", [])
		var clover_standing: bool = (refs.size() == 1 and String((refs[0] as Dictionary).get("seat_uid", "")).is_empty() and String((refs[0] as Dictionary).get("sprite", "")) == "clover_front.png")
		_check(mgrid.size() == 16 and (mgrid[0] as Array).size() == 18, "layout %s minimap is 18x16" % lid)
		_check((sc.get("buildings", []) as Array).is_empty(), "layout %s wild scene has 0 buildings" % lid)
		_check(has_apple and has_stall and w_cnt > 0 and clover_standing, "layout %s has apple trees, camp stall, water, calm Clover" % lid)
	_check(water_sigs.size() >= 3, "4 wild island layouts have distinct water layouts")

	# 2. Persistent wild arrival -> layout apply -> site validation -> tent pitch -> enter tent
	var slot_name: String = _make_temp_slot("upgrade")
	var g := _spawn_game(slot_name)
	await _frames(8)
	await physics_frame
	await physics_frame

	var rt: ValleyGameplayRuntime = g.gameplay_runtime
	var loader: ValleySceneLoader = g.scene_loader
	var ws = g.world_session
	_check(rt.onboarding != null and rt.onboarding.phase == "settled" and rt.onboarding.settlement_stage == "cottage", "default test game keeps backward-compatible settled cottage state")

	rt.begin_fresh_wild_arrival()
	_check(rt.onboarding.phase == "ticket" and rt.onboarding.settlement_stage == "wild", "begin_fresh_wild_arrival initializes wild stage")
	_check(rt.economy.get_balance("player") == 0, "fresh wild arrival starts player balance at 0")

	var apply_res: Dictionary = rt.apply_wild_island_layout("east_cove")
	await _frames(4)
	await physics_frame
	_check(bool(apply_res.get("ok", false)) and loader.outdoor_buildings.is_empty(), "apply_wild_island_layout east_cove clears prebuilt cottage")
	_check(loader.resident_actors.size() == 1 and loader.resident_actors[0].state == ValleyResidentActor.State.STANDING, "Clover stands calmly on wild island (no waving/seat)")
	_check(loader.resident_actors[0].active_bubble_info.is_empty(), "Clover has no unprompted canned bubble on landing")

	# Check invalid tent placement on water (east_cove water is around cx=14,cz=9 -> x=11.0, z=5.0)
	var bad_site: Dictionary = Layouts.validate_tent_site(Vector3(11.0, 0.0, 5.0), g.terrain_grid, loader.spawned_records)
	_check(not bool(bad_site.get("ok", true)), "validate_tent_site rejects water tile in east_cove")

	# Check invalid tent placement near market stall ([3.2, 0.0, 0.6] in east_cove)
	var stall_site: Dictionary = Layouts.validate_tent_site(Vector3(3.2, 0.0, 1.0), g.terrain_grid, loader.spawned_records)
	_check(not bool(stall_site.get("ok", true)), "validate_tent_site rejects overlapping camp stall")

	# Valid open meadow on east_cove: (-2.0, 0.0, -2.0)
	var tent_target := Vector3(-2.0, 0.0, -2.0)
	rt.onboarding.submit_ticket("小岚", 7, 14, "east_cove")
	var pitch_res: Dictionary = rt.pitch_camp_tent(tent_target)
	await _frames(4)
	await physics_frame
	_check(bool(pitch_res.get("ok", false)), "pitch_camp_tent succeeds on flat dry meadow")
	_check(rt.onboarding.settlement_stage == "tent", "settlement_stage advances to tent")
	_check(rt.onboarding.phase == "gather_fruit", "onboarding phase advances from pitch_tent to gather_fruit")
	var tent_rec: Dictionary = loader.find_record_by_uid("starter_camp_tent_01")
	var fire_rec: Dictionary = loader.find_record_by_uid("starter_campfire_01")
	_check(not tent_rec.is_empty() and String(tent_rec.data.get("portal_to", "")) == ValleyWorldTopology.FORMAL_STARTER_TENT_PATH, "tent spawned with portal_to 03_starter_tent.json")
	_check(not fire_rec.is_empty(), "campfire spawned alongside pitched tent")

	# Map check during tent stage shows tent (not cottage)
	g.pocket_hud.open_modal("map")
	await _frames(4)
	var tent_map_titles: Array[String] = []
	for ch in g.pocket_hud.map_nav_vbox.get_children():
		if ch is Button and ch.get("title_str") is String:
			tent_map_titles.append(String(ch.get("title_str")))
	_check(tent_map_titles.has("露营帐篷") and not tent_map_titles.has("晴窗小屋"), "map modal shows 露营帐篷 while in tent stage")
	g.pocket_hud.open_modal("")
	await _frames(2)

	# Enter tent interior and verify relocated book with partial progress
	var entered_tent: bool = g.load_scene_by_path(ValleyWorldTopology.FORMAL_STARTER_TENT_PATH)
	await _frames(6)
	await physics_frame
	_check(entered_tent and loader.current_scene_path == ValleyWorldTopology.FORMAL_STARTER_TENT_PATH, "player can enter 03_starter_tent.json")
	_check(String(loader.room_spec.get("exit_portal_to", "")) == ValleyWorldTopology.FORMAL_STARTER_OUTDOOR_PATH, "tent exit points back to starter island")
	var book_in_tent: Dictionary = ws.item_ledger.get_item("item_book_starter_01")
	var book_loc: Dictionary = book_in_tent.get("location", {}) as Dictionary
	_check(String(book_loc.get("scene_path", "")) == ValleyWorldTopology.FORMAL_STARTER_TENT_PATH and String(book_loc.get("host_uid", "")) == "tent_crate_table", "starter book located on tent_crate_table inside tent")
	_check(not loader.find_record_by_uid("item_book_starter_01").is_empty(), "starter book physically reconciled inside tent")

	# Simulate reading inside tent (progress = 0.42)
	ws.item_ledger.advance_reading_progress("item_book_starter_01", 0.42, "clover")
	var prog_before: float = float((ws.item_ledger.get_item("item_book_starter_01").get("state", {}) as Dictionary).get("reading_progress", 0.0))
	_check(absf(prog_before - 0.42) < 0.01, "book reading progress advanced to 0.42 inside tent")

	# Exit back outside
	_check(g.load_scene_by_path(ValleyWorldTopology.FORMAL_STARTER_OUTDOOR_PATH), "return from tent to wild outdoor island")
	await _frames(4)
	await physics_frame

	# 3. Attempt upgrade below 800 coins -> cleanly rejected with zero mutation
	rt.onboarding.complete_naming(1700000000)
	rt.economy.set_balance("player", 500, "test_short")
	var fail_up: Dictionary = rt.upgrade_tent_to_cottage()
	_check(not bool(fail_up.get("ok", true)) and String(fail_up.get("reason", "")) == "insufficient_funds", "upgrade rejected below 800 coins")
	_check(rt.onboarding.settlement_stage == "tent" and rt.economy.get_balance("player") == 500 and not loader.find_record_by_uid("starter_camp_tent_01").is_empty(), "failed upgrade leaves tent and 500 coins intact")

	# 4. Credit +300 -> 800 coins, check Shop banner & execute atomic upgrade
	rt.economy.credit("player", 300, "test_topup")
	g.pocket_hud.open_modal("shop")
	await _frames(4)
	var shop_has_upgrade: bool = false
	for lbl_v in g.pocket_hud.shop_modal.find_children("*", "Label", true, false):
		if "晴窗小屋建设计划" in (lbl_v as Label).text:
			shop_has_upgrade = true
			break
	_check(shop_has_upgrade, "shop modal shows cottage upgrade plan during tent stage")
	g.pocket_hud.open_modal("")
	await _frames(2)

	var up_res: Dictionary = rt.upgrade_tent_to_cottage()
	await _frames(6)
	await physics_frame
	_check(bool(up_res.get("ok", false)), "upgrade_tent_to_cottage succeeds with 800 coins")
	_check(rt.economy.get_balance("player") == 0, "800 coins debited atomically")
	_check(rt.onboarding.settlement_stage == "cottage", "settlement_stage updated to cottage")
	_check(loader.find_record_by_uid("starter_camp_tent_01").is_empty() and loader.find_record_by_uid("starter_campfire_01").is_empty(), "tent and campfire removed after cottage upgrade")
	_check(loader.outdoor_buildings.size() == 1 and String(loader.outdoor_buildings[0].get("id", "")) == ValleyWorldTopology.FORMAL_STARTER_COTTAGE_KEY, "bldg_starter_cottage spawned at tent site")
	_check(not loader.find_record_by_uid("door_oak_entry_01").is_empty() and not loader.find_record_by_uid("starter_garden_01").is_empty(), "cottage door and starter garden bed spawned")

	# Check migrated item & reading progress + journal log
	var mig_book: Dictionary = ws.item_ledger.get_item("item_book_starter_01")
	var mig_loc: Dictionary = mig_book.get("location", {}) as Dictionary
	var mig_prog: float = float((mig_book.get("state", {}) as Dictionary).get("reading_progress", 0.0))
	_check(String(mig_loc.get("scene_path", "")) == ValleyWorldTopology.FORMAL_STARTER_COTTAGE_PATH and String(mig_loc.get("host_uid", "")) == "cottage_reading_desk", "tent book migrated onto cottage_reading_desk")
	_check(absf(mig_prog - 0.42) < 0.01, "cottage upgrade preserved 0.42 reading progress")

	var has_cottage_journal: bool = false
	for je in ws.journal_ledger.query_entries():
		if "晴窗小屋落成" in String((je as Dictionary).get("summary", "")):
			has_cottage_journal = true
			break
	_check(has_cottage_journal, "journal records 晴窗小屋落成")

	# 5. Reload saved slot -> persists upgraded cottage, zero tent, and preserved progress
	_free_game(g)
	await _frames(5)
	var g2 := _spawn_game(slot_name)
	await _frames(8)
	await physics_frame
	var rt2: ValleyGameplayRuntime = g2.gameplay_runtime
	_check(rt2.onboarding.settlement_stage == "cottage" and rt2.onboarding.phase == "settled", "reload restores settled cottage state")
	_check(g2.scene_loader.outdoor_buildings.size() == 1 and g2.scene_loader.find_record_by_uid("starter_camp_tent_01").is_empty(), "reload restores cottage without tent")
	_check(g2.load_scene_by_path(ValleyWorldTopology.FORMAL_STARTER_COTTAGE_PATH), "enter upgraded cottage after reload")
	await _frames(4)
	var rel_book_prog: float = float((g2.world_session.item_ledger.get_item("item_book_starter_01").get("state", {}) as Dictionary).get("reading_progress", 0.0))
	_check(absf(rel_book_prog - 0.42) < 0.01 and not g2.scene_loader.find_record_by_uid("item_book_starter_01").is_empty(), "upgraded cottage interior spawns migrated book with preserved progress after reload")

	_free_game(g2)
	await _frames(4)
	_cleanup_temp_slots()
	print("CAMPING_UPGRADE checks=", checks, " failures=", failures)
	quit(1 if failures else 0)
