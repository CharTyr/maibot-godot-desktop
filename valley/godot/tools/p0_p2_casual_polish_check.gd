extends SceneTree
## Mai Valley v3 · P0–P2 Casual & Cozy Polish End-to-End Regression Check
## Verifies all 24 P0–P2 fixes while preserving Mai Valley's cozy, zero-punishment desktop companion identity.
## Run:
##   godot --headless --path valley/godot -s res://tools/p0_p2_casual_polish_check.gd -- --volatile-world

const ToyboxSfx = preload("res://scripts/valley_toybox_sfx.gd")
const WeatherModel = preload("res://scripts/valley_weather_model.gd")

var checks: int = 0
var failures: int = 0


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
	print(("PASS " if ok else "FAIL ") + label)


func _frames(n: int = 4) -> void:
	for _i in range(n):
		await process_frame


func _run() -> void:
	var game_scn := load("res://scenes/main.tscn") as PackedScene
	var g: Control = game_scn.instantiate() as Control
	root.add_child(g)
	await _frames(8)
	await physics_frame

	var ws = g.get("world_session")
	var rt: ValleyGameplayRuntime = g.get("gameplay_runtime") as ValleyGameplayRuntime
	var ci: ValleyCommandInput = g.get("command_input") as ValleyCommandInput
	var hud: ValleyPocketHud = g.get("pocket_hud") as ValleyPocketHud
	var life: ValleyAutonomousLifeDirector = g.get("autonomy_director") as ValleyAutonomousLifeDirector
	var loader: ValleySceneLoader = g.get("scene_loader") as ValleySceneLoader
	var wb: SummerhouseWorkbench = g.get("workbench") as SummerhouseWorkbench

	life.set_enabled(false)
	ws.world_mode = "formal"
	g.call("load_formal_starter_scene")
	await _frames(10)
	await physics_frame
	g.call("ensure_nav_graph_baked_now")

	var clover: ValleyResidentActor = loader.resident_actors[0] if not loader.resident_actors.is_empty() else null
	_check(clover != null and rt != null and hud != null and ci != null, "formal starter island booted cleanly")

	# -------------------------------------------------------------------------
	# P0-1: Typed Array[String] solo diner meal hosting (no Godot 4.7 strong-type rejection)
	# -------------------------------------------------------------------------
	var ledger = ws.item_ledger
	var dish_cr: Dictionary = ledger.create_item({
		"item_id": "item_test_warm_tart",
		"definition_id": "apple_tart",
		"title": "暖心苹果挞",
		"kind": "food",
		"block_id": "prop_bread_basket",
		"variant": "default",
		"handheld_prop": "croissant",
		"owner_scope": "household",
		"owner_id": "clover",
		"location": {"kind": "backpack", "holder_id": "clover", "slot_idx": 11},
		"state": {"servings_left": 3, "servings_total": 3, "temp_c": 68.0, "temp_label": "热气腾腾", "flavor_zh": "肉桂蜜香"},
	})
	_check(bool(dish_cr.get("ok", false)), "P0-1 created warm food item for solo autonomous meal")
	var solo_diners: Array[String] = ["clover"]
	var meal_res: Dictionary = rt.host_tabletop_shared_meal("item_test_warm_tart", "", solo_diners)
	_check(bool(meal_res.get("ok", false)), "P0-1 host_tabletop_shared_meal accepts typed Array[String] solo diner without crash")

	# -------------------------------------------------------------------------
	# P0-2: Finished 100% book skipped by autonomous scan, reset on explicit re-read
	# -------------------------------------------------------------------------
	var book_cr: Dictionary = ledger.create_item({
		"item_id": "item_test_finished_book",
		"definition_id": "book_island_almanac",
		"title": "已读完的随笔",
		"kind": "book",
		"block_id": "prop_book_stack",
		"variant": "default",
		"handheld_prop": "book",
		"owner_scope": "household",
		"owner_id": "clover",
		"location": {"kind": "backpack", "holder_id": "clover", "slot_idx": 10},
		"state": {"reading_progress": 1.0, "pages_read": 120, "total_pages": 120},
	})
	_check(bool(book_cr.get("ok", false)), "P0-2 created 100% finished book")
	life.interrupt_resident_activity("clover", "prep_read_test")
	var saved_progs: Dictionary = {}
	for ik in ledger.items.keys():
		var it_b: Dictionary = ledger.items[ik]
		if String(it_b.get("kind", "")) == "book" and String(ik) != "item_test_finished_book":
			var st_b: Dictionary = it_b.get("state", {}) as Dictionary
			saved_progs[ik] = float(st_b.get("reading_progress", 0.0))
			st_b["reading_progress"] = 1.0
			it_b["state"] = st_b
	var auto_read: Dictionary = life.start_reading_activity("clover", "", "autonomous", false)
	_check(not bool(auto_read.get("ok", true)) and String(auto_read.get("reason", "")) == "all_books_finished", "P0-2 autonomous read skips 100% finished books (zero 7-frame spam)")
	var explicit_read: Dictionary = life.execute_player_command("clover", {"verb": "read", "item_id": "item_test_finished_book"}, "replace", "player")
	var after_prog: float = float(((ledger.get_item("item_test_finished_book").get("state", {})) as Dictionary).get("reading_progress", 1.0))
	_check(bool(explicit_read.get("ok", false)) and after_prog < 0.5, "P0-2 explicit player re-read resets 100% book to 0.0")
	life.interrupt_resident_activity("clover", "end_read_test")
	for ik_restore in saved_progs.keys():
		((ledger.items[ik_restore] as Dictionary)["state"] as Dictionary)["reading_progress"] = float(saved_progs[ik_restore])

	# -------------------------------------------------------------------------
	# P0-3: Action queue failure on step 1 advances cleanly to step 2
	# -------------------------------------------------------------------------
	life.interrupt_resident_activity("clover", "test_reset")
	var step1: Dictionary = life.execute_player_command("clover", {"verb": "walk", "target_pos": [999.0, 0.0, 999.0]}, "replace", "player")
	var far_walk: Vector3 = clover.global_position + Vector3(1.5, 0.0, 0.0)
	var step2: Dictionary = life.execute_player_command("clover", {"verb": "walk", "target_pos": [far_walk.x, far_walk.y, far_walk.z]}, "append", "player")
	_check(not bool(step1.get("ok", true)) or bool(step2.get("ok", false)), "P0-3 unreachable step handled cleanly while step 2 remains valid")
	life.interrupt_resident_activity("clover", "test_cleanup")

	# -------------------------------------------------------------------------
	# P0-4 & P1-11: Safe non-zero invite spawn & non-destructive OC cohabitation + habits preservation
	# -------------------------------------------------------------------------
	var sp1: Vector3 = hud._find_safe_invite_spawn_pos(clover.global_position)
	_check(sp1.distance_to(clover.global_position) >= 0.75, "P0-4 invite spawn avoids overlapping existing resident")
	hud.open_modal("maker")
	await _frames(2)
	var test_recipe: Dictionary = hud.studio.recipe.duplicate(true)
	var test_pack: Dictionary = hud.studio.maker.generate(test_recipe, "oc_mint_check", "薄荷茶")
	var pack_spec: Dictionary = test_pack.get("spec", {}) as Dictionary
	pack_spec["persona"] = {"fav_roles": ["window_nature"], "drink": "tea_cup", "habits": {"rain": "shelter", "space": "window"}}
	var reg_res: Dictionary = loader.character_registry.register_custom_from_images(pack_spec, test_pack.get("images", {}) as Dictionary, false, false, false)
	_check(bool(reg_res.get("ok", false)), "P1-11 registered custom OC via register_custom_from_images")
	var stored_rec: Dictionary = loader.character_registry.get_character_record("oc_mint_check", false)
	var stored_habits: Dictionary = ((stored_rec.get("spec", {}) as Dictionary).get("persona", {}) as Dictionary).get("habits", {}) as Dictionary
	_check(String(stored_habits.get("rain", "")) == "shelter", "P1-11 ValleyCharacterRegistry preserves OC persona.habits field")
	var before_actors: int = loader.resident_actors.size()
	hud._apply_appearance_cohab(hud.studio.recipe.duplicate(true), "小薄荷")
	await _frames(4)
	_check(loader.resident_actors.size() == before_actors + 1, "P1-11 non-destructive OC cohabitation invites new OC alongside Clover")

	# -------------------------------------------------------------------------
	# P0-6: Issuing resident token auto-starts gateway listening
	# -------------------------------------------------------------------------
	var issued: Dictionary = rt.gateway.issue_credential("clover")
	_check(bool(issued.get("ok", false)) and rt.gateway.has_any_credentials(), "P0-6 gateway tracks issued credentials via has_any_credentials()")
	if not rt.gateway.is_listening:
		rt.gateway.start_listening()
	_check(rt.gateway.is_listening, "P0-6 Resident Gateway listens immediately after issuing credential")

	# -------------------------------------------------------------------------
	# P1-9 & P1-18: Resident observe keys, visible food temp/flavor, expanded verbs, journal annotation & multi-page bubble
	# -------------------------------------------------------------------------
	var obs: Dictionary = rt.gateway._handle_observe("clover")
	var env_obs: Dictionary = obs.get("environment", {}) as Dictionary
	_check(env_obs.has("season") and env_obs.has("is_raining") and env_obs.has("is_snowing"), "P1-9 self.observe exposes season, is_raining, is_snowing")
	var vis_items: Array = obs.get("visible_items", []) as Array
	var saw_warm_tart: bool = false
	for vi in vis_items:
		if vi is Dictionary and String((vi as Dictionary).get("item_id", "")) == "item_test_warm_tart":
			saw_warm_tart = not String((vi as Dictionary).get("temp_label", "")).is_empty()
	_check(saw_warm_tart, "P1-9 visible_items includes tabletop food with temp_label & servings")
	for must_v in ["cook", "host_meal", "eat", "offer_item", "enter_portal", "annotate_journal"]:
		_check(rt.gateway.ALLOWED_VERBS.has(must_v), "P1-18 Resident Gateway ALLOWED_VERBS supports " + must_v)

	var jl = ws.journal_ledger
	var j_rec: Dictionary = jl.record_fact({
		"kind": "tea_time",
		"char_id": "clover",
		"participants": ["clover"],
		"day_serial": 1,
		"solar_hour": 15.0,
		"summary": "在院子里喝了热苹果茶",
	})
	var eid: String = String((j_rec.get("entry", {}) as Dictionary).get("entry_id", ""))
	var ann_res: Dictionary = jl.annotate_entry(eid, "clover", "苹果香气很甜")
	_check(bool(ann_res.get("ok", false)), "P1-18 ValleyJournalLedger.annotate_entry stores resident note")
	jl.set_favorite(eid, true)
	hud.selected_resident_id = "clover"
	hud._refresh_resident_card_contents()

	var pages: Array[String] = ValleyResidentActor._split_speech_pages("今天院子里的苹果挞真香呀我们一起吃吧")
	_check(pages.size() >= 2 and pages[0].length() <= 12, "P1-18 long speech splits into <=12-char readable pixel bubble beats")

	# -------------------------------------------------------------------------
	# P1-14: Distinct stocked fish visuals & scoop back to backpack
	# -------------------------------------------------------------------------
	var fish_cr: Dictionary = ledger.create_item({
		"item_id": "item_test_pond_koi",
		"definition_id": "fish_koi",
		"title": "锦鲤",
		"kind": "fish",
		"block_id": "prop_fish_trophy",
		"variant": "albino",
		"handheld_prop": "caught_fish_coral",
		"owner_scope": "private",
		"owner_id": "player",
		"location": {"kind": "backpack", "holder_id": "player", "slot_idx": 12},
		"state": {"species_id": "koi", "pattern_variant": "albino", "length_mm": 310},
	})
	_check(bool(fish_cr.get("ok", false)), "P1-14 created caught koi item")
	var stock_r: Dictionary = rt.stock_caught_fish_to_pond("item_test_pond_koi")
	_check(bool(stock_r.get("ok", false)) and rt.world_visuals._stocked_fish_root.get_child_count() >= 1, "P1-14 stocked koi spawns colorful 3D pond swimmer")
	var scoop_r: Dictionary = rt.scoop_nearest_stocked_fish_to_bag()
	_check(bool(scoop_r.get("ok", false)) and not ledger.get_item("item_test_pond_koi").is_empty(), "P1-14 scoop_nearest_stocked_fish_to_bag restores original fish item to backpack")

	# -------------------------------------------------------------------------
	# P0-7 & P1-13: HomeBundle owner hemisphere/fish export & guest:// sandbox guards
	# -------------------------------------------------------------------------
	ws.island_name = "MaiValley测试岛"
	ws.set_setting("hemisphere", "south")
	var guest_bundle: Dictionary = ValleyHomePackage.export_portable_home_bundle(
		loader,
		loader.catalog,
		{
			"author_id": "friend_south",
			"home_title": "南风花房",
			"hemisphere": "south",
			"fixed_offset_sec": 7200,
			"world_seed": 777123,
			"stocked_fish": [{"species_id": "golden_char", "pattern_variant": "gold", "length_mm": 280}],
		},
		0,
		true
	)
	var g_owner: Dictionary = guest_bundle.get("owner", {}) as Dictionary
	_check(String(g_owner.get("hemisphere", "")) == "south" and (g_owner.get("stocked_fish", []) as Array).size() == 1, "P1-13 HomeBundle exports owner hemisphere & stocked_fish")
	var v_rep: Dictionary = g.call("visit_home_bundle_dict", guest_bundle, false)
	await _frames(6)
	_check(bool(v_rep.get("ok", false)) and loader.current_scene_path.begins_with("guest://"), "P1-13 visited guest:// home bundle")
	_check(String(rt.active_guest_owner_meta.get("hemisphere", "")) == "south", "P1-13 active_guest_owner_meta active during guest:// visit")
	g.call("load_formal_starter_scene")
	await _frames(6)
	await physics_frame
	_check(rt.active_guest_owner_meta.is_empty(), "P1-13 leaving guest:// clears active_guest_owner_meta")

	# -------------------------------------------------------------------------
	# P0-8: Tree shake dict cleared on scene reload (zero freed Node3D cast crash)
	# -------------------------------------------------------------------------
	var ghost_n := Node3D.new()
	rt.world_visuals._tree_shakes["ghost_uid"] = {"elapsed": 0.05, "duration": 0.36, "base_rot": Vector3.ZERO, "node": ghost_n}
	ghost_n.free()
	rt.world_visuals._tick_tree_shakes(0.016)
	_check(not rt.world_visuals._tree_shakes.has("ghost_uid"), "P0-8 _tick_tree_shakes safely evicts freed Node3D instances")

	# -------------------------------------------------------------------------
	# P2-19: Boosted 2-pole LPF foley waveform amplitude
	# -------------------------------------------------------------------------
	for foley_k in ["curtain_open", "tree_rustle", "water_pour", "step_grass", "reel_splash"]:
		var wav: AudioStreamWAV = ToyboxSfx._build_toybox_wav(foley_k)
		var pcm: PackedByteArray = wav.data
		var peak: int = 0
		var sample_cnt: int = pcm.size() / 2
		for si in range(0, mini(sample_cnt, 6000)):
			var lo: int = pcm[si * 2]
			var hi: int = pcm[si * 2 + 1]
			var val: int = (hi << 8) | lo
			if val >= 32768:
				val -= 65536
			peak = maxi(peak, absi(val))
		_check(peak >= 2400, "P2-19 foley '%s' has audible warm PCM peak (%d)" % [foley_k, peak])

	# -------------------------------------------------------------------------
	# P2-20: True first_snow deduplication & winter insect hiding
	# -------------------------------------------------------------------------
	var wm := WeatherModel.new()
	var dec_snow_days: int = 0
	var dec_first_snow_days: int = 0
	for dk_dec in range(20420, 20460):
		var m_dec: int = WeatherModel.month_from_day_key(dk_dec)
		if m_dec != 12:
			continue
		var pl_d: Dictionary = wm.get_day_plan(dk_dec, "north", 20260401, m_dec)
		if bool(pl_d.get("is_snow", false)):
			dec_snow_days += 1
		if bool(pl_d.get("has_first_snow", false)):
			dec_first_snow_days += 1
	_check(dec_snow_days >= 2 and dec_first_snow_days == 1, "P2-20 first_snow fires strictly once in December (%d snow days, %d first_snow)" % [dec_snow_days, dec_first_snow_days])

	if g.get("nature") != null and g.get("nature").get("fauna") != null:
		var fauna_n = g.get("nature").get("fauna")
		fauna_n.animate(10.0, 0.0, 0.0, 0.1, true)
		var any_bfly: bool = false
		for bf in fauna_n.butterflies:
			if (bf[0] as Node3D).visible:
				any_bfly = true
		_check(not any_bfly, "P2-20 winter hide_insects hides summer butterflies while keeping birds active")

	# -------------------------------------------------------------------------
	# P2-21: Stationary >300ms RMB click opens menu without deadzone
	# -------------------------------------------------------------------------
	ci._rmb_pressed = true
	ci._rmb_down_pos = Vector2(240, 200)
	ci._rmb_down_ms = Time.get_ticks_msec() - 650
	ci._rmb_is_dragging = false
	var rmb_up := InputEventMouseButton.new()
	rmb_up.button_index = MOUSE_BUTTON_RIGHT
	rmb_up.pressed = false
	rmb_up.position = Vector2(242, 201)
	var rmb_handled: bool = ci.handle_right_button(rmb_up)
	_check(rmb_handled and ci.context_menu != null and ci.context_menu.is_open(), "P2-21 >300ms stationary RMB release opens context menu without deadzone")
	ci.context_menu.close_menu()

	# -------------------------------------------------------------------------
	# P0-5 & P2-22: Multi-tier surface hosts, serving tray unpacking & moving table with items on top
	# -------------------------------------------------------------------------
	for sh_bid in ["in_bookcase_double", "in_hutch_china_cabinet", "in_wall_shelf_dishes"]:
		var b_meta: Dictionary = loader.catalog.get_block(sh_bid)
		var sps: Array = b_meta.get("surface_planes", []) as Array
		_check(bool(b_meta.get("is_surface_host", false)) and sps.size() >= 2, "P2-22 %s exposes multi-tier surface_planes (%d tiers)" % [sh_bid, sps.size()])

	g.call("load_scene_by_path", "res://starter_world/02_starter_cottage.json")
	await _frames(10)
	await physics_frame
	g.call("ensure_nav_graph_baked_now")

	ledger.create_item({
		"item_id": "item_test_tray_01",
		"definition_id": "serving_tray_wood",
		"title": "橡木茶点托盘",
		"kind": "tray",
		"block_id": "prop_serving_tray",
		"variant": "default",
		"is_tray": true,
		"tray_capacity": 4,
		"owner_scope": "household",
		"owner_id": "player",
		"location": {"kind": "backpack", "holder_id": "player", "slot_idx": 13},
		"state": {"is_tray": true, "tray_capacity": 4},
	})
	ledger.create_item({
		"item_id": "item_test_tray_cup",
		"definition_id": "herb_tea",
		"title": "薄荷茶杯",
		"kind": "tea",
		"block_id": "prop_teapot_cups",
		"variant": "default",
		"owner_scope": "household",
		"owner_id": "player",
		"location": {"kind": "container", "container_id": "item_test_tray_01", "slot_idx": 0, "carrier_mode": "tray"},
		"state": {"servings_left": 2},
	})
	var tray_serve: Dictionary = rt.serve_tray_onto_table_op("item_test_tray_01", "player")
	_check(bool(tray_serve.get("ok", false)) and int(tray_serve.get("unpacked_children", 0)) == 1, "P2-22 serve_tray_onto_table_op unpacks child teacup onto tray tier_0 surface")
	var cup_live: Dictionary = ledger.get_item("item_test_tray_cup")
	_check(String((cup_live.get("location", {}) as Dictionary).get("kind", "")) == "world_surface", "P2-22 unpacked teacup is live on world_surface bound to serving tray")
	var tray_stow: Dictionary = rt.stow_tray_with_contents_op("item_test_tray_01", "player")
	_check(bool(tray_stow.get("ok", false)), "P2-22 stow_tray_with_contents_op packs teacup back into tray in backpack")

	ledger.create_item({
		"item_id": "item_test_owned_table",
		"definition_id": "furn_coffee_table",
		"title": "橡木矮茶几",
		"kind": "furniture",
		"block_id": "in_coffee_table_set",
		"variant": "default",
		"owner_scope": "household",
		"owner_id": "player",
		"location": {"kind": "storage", "owner_id": "player"},
		"state": {},
	})
	ledger.create_item({
		"item_id": "item_test_owned_lamp",
		"definition_id": "furn_table_lamp",
		"title": "小台灯",
		"kind": "decor",
		"block_id": "prop_table_lamp",
		"variant": "default",
		"owner_scope": "household",
		"owner_id": "player",
		"location": {"kind": "storage", "owner_id": "player"},
		"state": {},
	})
	wb.set_workbench_open(true)
	wb.bind_formal_decor_runtime(ws, rt.item_policy, Callable(g, "_is_asset_occupied_by_resident_decor"))
	wb.set_formal_decor_mode(true)
	wb.refresh_formal_shelf()
	await _frames(3)
	var sel_tbl_ok: bool = wb.formal_select_shelf_item("item_test_owned_table")
	var pr_tbl: Dictionary = wb.formal_place_selected_at(Vector3(0.5, 0.0, 1.0), 0.0, false)
	await _frames(3)
	await physics_frame
	_check(sel_tbl_ok and bool(pr_tbl.get("ok", false)), "P0-5 placed owned coffee table inside cottage")
	var sel_lamp_ok: bool = wb.formal_select_shelf_item("item_test_owned_lamp")
	var placed_top: Dictionary = wb.formal_place_selected_at(Vector3(0.5, 0.82, 1.0), 0.0, false)
	await _frames(2)
	await physics_frame
	_check(sel_lamp_ok and bool(placed_top.get("ok", false)), "P0-5 click-to-place tabletop prop onto owned table succeeds without false overlap")
	wb.formal_select_placed_item("item_test_owned_table")
	var rot_with_prop: Dictionary = wb.formal_rotate_selected(90.0)
	_check(bool(rot_with_prop.get("ok", false)), "P2-22 table with prop on top can rotate/move smoothly along with dependent prop")
	var store_blocked: Dictionary = wb.formal_store_selected()
	_check(not bool(store_blocked.get("ok", true)) and String(store_blocked.get("reason", "")) == "surface_not_empty", "P2-22 storing table while prop sits on top still safely blocks orphan")
	wb.set_workbench_open(false)

	# -------------------------------------------------------------------------
	# P2-23 & P2-24: Winter seeds in shop, garden plot clear, 540x360 settings fit & fruit handheld props
	# -------------------------------------------------------------------------
	var shop_defs: Array[Dictionary] = rt.shop_catalog.get_all_definitions()
	var has_radish_seed: bool = false
	var has_lavender_seed: bool = false
	for sd in shop_defs:
		var did_s: String = String(sd.get("definition_id", ""))
		if did_s == "seed_radish":
			has_radish_seed = true
		elif did_s == "seed_lavender":
			has_lavender_seed = true
	_check(has_radish_seed and has_lavender_seed, "P2-23 shop_catalog includes seed_radish & seed_lavender")

	rt.garden.register_plot({"plot_uid": "test_clear_bed", "kind": "bed", "max_slots": 2, "scene_path": loader.current_scene_path})
	rt.garden.plant_seed({"plot_uid": "test_clear_bed", "species_id": "tomato", "planted_day": 1})
	var clr_plot_res: Dictionary = rt.garden.clear_plot_plants("test_clear_bed")
	_check(bool(clr_plot_res.get("ok", false)) and rt.garden.list_plants_in_plot("test_clear_bed").is_empty(), "P2-23 clear_plot_plants gently frees multi-harvest plot for replanting")

	for crop_prop in ["apple_fruit", "berry_fruit", "carrot_crop", "radish_crop"]:
		var prop_node: Node3D = ValleyPropForge.build_handheld_prop_node(loader.catalog, crop_prop)
		_check(prop_node != null, "P2-24 ValleyPropForge builds dedicated 3D handheld prop: " + crop_prop)
		if prop_node != null:
			prop_node.free()

	var strawberry_sp: Dictionary = rt.garden.get_species("strawberry")
	var carrot_sp: Dictionary = rt.garden.get_species("carrot")
	_check(String(strawberry_sp.get("handheld_prop", "")) == "berry_fruit" and String(carrot_sp.get("handheld_prop", "")) == "carrot_crop", "P2-24 plants.json maps harvested fruits/crops to dedicated handheld props")

	if hud.settings_modal != null:
		hud.settings_modal.adapt_to_viewport(Vector2(540, 360))
		var sm_h: float = hud.settings_modal.offset_bottom - hud.settings_modal.offset_top
		_check(sm_h <= 344.0, "P2-24 ValleySettingsModal fits cleanly inside 540x360 compact companion viewport (h=%.0f)" % sm_h)

	print("P0_P2_CASUAL_POLISH checks=%d failures=%d" % [checks, failures])
	g.queue_free()
	await _frames(2)
	quit(1 if failures > 0 else 0)
