extends SceneTree
## Godot --headless --audio-driver Dummy --fixed-fps 30 --path valley/godot --script res://tools/owned_decor_check.gd
## 验证 Mai Valley Stage 2 消费级浅色自有物品装修台、正式初始世界场景扩充、全品类 3D 缩略图与光影预览隔离。

const ItemLedger = preload("res://scripts/valley_item_ledger.gd")
const ItemPolicy = preload("res://scripts/valley_item_policy.gd")

const STARTER_ISLAND := "res://starter_world/01_starter_island.json"
const STARTER_COTTAGE := "res://starter_world/02_starter_cottage.json"

var checks: int = 0
var failures: int = 0
var _temp_slots: Array[String] = []


func _initialize() -> void:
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
	var s := "qa_owned_decor_%s_%d_%d" % [tag, OS.get_process_id(), Time.get_ticks_usec()]
	_temp_slots.append(s)
	return s


func _cleanup_temp_slots() -> void:
	for slot in _temp_slots:
		var abs_dir := ProjectSettings.globalize_path("user://worlds/" + slot)
		for fn in ["world.json", "world.json.bak", "world.json.tmp", "world.json.bak.tmp"]:
			var fp := abs_dir.path_join(fn)
			if FileAccess.file_exists(fp):
				DirAccess.remove_absolute(fp)
		if DirAccess.dir_exists_absolute(abs_dir):
			DirAccess.remove_absolute(abs_dir)
	_temp_slots.clear()


func _validate_ledger(ledger, label: String) -> void:
	var res: Dictionary = ItemLedger.validate_items_dict(ledger.items)
	_check(bool(res.get("ok", false)), "ledger valid (%s): %s" % [label, String(res.get("reason", "ok"))])


func _count_live_nodes_for_item(loader: ValleySceneLoader, item_id: String) -> int:
	var cnt: int = 0
	for rec in loader.spawned_records:
		var d: Dictionary = rec.get("data", {})
		if String(d.get("item_id", "")) == item_id:
			cnt += 1
	return cnt


func _run() -> void:
	root.size = Vector2i(1320, 828)
	var slot := _make_temp_slot("main")
	var g = load("res://scenes/main.tscn").instantiate()
	g.set("startup_world_slot_override", slot)
	root.add_child(g)
	g.autonomy_director.set_enabled(false)
	await _frames(8)
	await physics_frame
	await physics_frame

	var loader: ValleySceneLoader = g.scene_loader
	var wb: SummerhouseWorkbench = g.workbench
	var ws = g.world_session
	var ledger = ws.item_ledger
	var policy = ItemPolicy.new()

	# -------------------------------------------------------------------------
	# 1. Starter island & starter cottage world expansion verification
	# -------------------------------------------------------------------------
	_check(loader.current_scene_path == STARTER_ISLAND, "loads formal starter island")
	for req_uid in [
		"door_oak_entry_01", "starter_yard_bench_01", "starter_yard_table_01", "starter_yard_chair_01",
		"starter_shop_01", "starter_garden_01", "starter_yard_chair_02", "starter_yard_teapot_01",
		"starter_pond_lantern_01", "starter_pond_creel_01", "starter_door_herb_01", "starter_path_mailbox_01"
	]:
		_check(not loader.find_record_by_uid(req_uid).is_empty(), "starter island has " + req_uid)
	var shop_rec: Dictionary = loader.find_record_by_uid("starter_shop_01")
	_check(String((shop_rec.get("data", {}) as Dictionary).get("id", "")) == "ugc_market_stall", "starter_shop_01 uses ugc_market_stall")
	var teapot_rec: Dictionary = loader.find_record_by_uid("starter_yard_teapot_01")
	_check(String(((teapot_rec.get("data", {}) as Dictionary).get("surface_binding", {}) as Dictionary).get("host_uid", "")) == "starter_yard_table_01", "yard teapot bound to yard table surface")

	# Verify cottage expansion & preserved starter book
	_check(g.load_scene_by_path(STARTER_COTTAGE), "load starter cottage")
	await _frames(6)
	await physics_frame
	for cot_uid in [
		"cottage_reading_desk", "item_book_starter_01", "cottage_desk_chair", "cottage_bookcase_01",
		"cottage_window_armchair", "cottage_bed_01", "cottage_nightstand_01",
		"cottage_cook_counter_01", "cottage_bed_rug_01", "cottage_nightstand_mug_01", "cottage_doormat_01"
	]:
		_check(not loader.find_record_by_uid(cot_uid).is_empty(), "starter cottage has " + cot_uid)
	var mug_rec: Dictionary = loader.find_record_by_uid("cottage_nightstand_mug_01")
	_check(String(((mug_rec.get("data", {}) as Dictionary).get("surface_binding", {}) as Dictionary).get("host_uid", "")) == "cottage_nightstand_01", "nightstand mug bound to nightstand surface")

	# -------------------------------------------------------------------------
	# 2. Full-category real 3D models & UgcThumbnailBaker 3D icons
	# -------------------------------------------------------------------------
	var baker: UgcThumbnailBaker = wb.thumb_baker
	_check(baker != null, "thumb_baker ready")
	var sample_gameplay_ids: Array[String] = [
		"fishing_rod", "fish_creel", "watering_can", "seed_tomato", "seed_strawberry",
		"seed_carrot", "seed_daisy", "tea_leaves_starter", "wheat_flour_starter",
		"serving_tray_wood", "picnic_basket", "apple_tart", "herb_tea", "baked_carp",
		"strawberry_toast", "carrot_soup", "wildflower_salad", "island_harvest_stew",
		"sunny_crucian", "moonlight_bass", "amber_koi", "startail_betta",
		"apple", "tomato", "strawberry", "herb_mint", "carrot", "radish", "daisy", "lavender", "tulip",
		"prop_garden_bed", "prop_tea_cook_counter", "prop_low_lantern_wood"
	]
	var missing_models: Array[String] = []
	var bad_icons: Array[String] = []
	for gid in sample_gameplay_ids:
		var pair := UgcThumbnailBaker.resolve_gameplay_visual_pair(gid, "default")
		if not g.catalog.has_block(pair[0]):
			missing_models.append(gid + "->" + pair[0])
			continue
		var tex: Texture2D = baker.get_item_icon_texture(gid, "default")
		if tex == null or tex.get_width() != 32 or tex.get_height() != 32:
			bad_icons.append(gid)
	_check(missing_models.is_empty(), "all gameplay categories have real 3D catalog models: " + str(missing_models))
	_check(bad_icons.is_empty(), "all gameplay categories produce valid 32x32 3D icons: " + str(bad_icons))

	# -------------------------------------------------------------------------
	# 3. Formal warm-atelier owned-decor mode & zero dev-slop UI check
	# -------------------------------------------------------------------------
	wb.bind_formal_decor_runtime(ws, policy)
	wb.set_formal_decor_mode(true)
	wb.set_workbench_open(true)
	await _frames(4)
	_check(wb.is_open and wb.is_formal_decor_mode, "workbench opens in formal warm-atelier decor mode")
	_check(wb.formal_decor_root != null and wb.formal_decor_root.visible, "formal decor UI root is visible")
	_check(wb.top_bar != null and not wb.top_bar.visible and wb.bottom_panel != null and not wb.bottom_panel.visible, "dev UI roots completely hidden in formal mode")

	var forbidden_hits: Array[String] = []
	var found_texts: Array[String] = []
	for desc in wb.formal_decor_root.find_children("*", "", true, false):
		var t_s: String = ""
		if desc is Button:
			t_s = (desc as Button).text
		elif desc is Label:
			t_s = (desc as Label).text
		if not t_s.is_empty():
			found_texts.append(t_s)
			for bad_kw in ["克隆", "-宽", "删", "[Space]", "[Y]", "[\\]", "[~]", "[M]", "[U]", "inst_uid", "user://", "res://"]:
				if bad_kw in t_s:
					forbidden_hits.append(t_s)
	_check(forbidden_hits.is_empty(), "formal decor UI contains zero clone/delete/dev-keycap text: " + str(forbidden_hits))
	_check("家具" in found_texts and "摆件" in found_texts and "植物" in found_texts and "完成" in found_texts, "formal decor UI exposes 家具/摆件/植物/完成")
	_check("放这" in found_texts and "旋转" in found_texts and "收回" in found_texts, "formal decor capsule exposes 放这/旋转/收回")

	# -------------------------------------------------------------------------
	# 4. Seed owned storage/backpack items & test filtering (exclude loaned & non-owner)
	# -------------------------------------------------------------------------
	var r1: Dictionary = ledger.create_item({
		"item_id": "item_decor_chair_01",
		"kind": "furniture",
		"title": "实木椅",
		"block_id": "in_chair_wood",
		"variant": "sage",
		"owner_scope": "private",
		"owner_id": "player",
		"location": {"kind": "storage", "owner_id": "player"},
	})
	var r2: Dictionary = ledger.create_item({
		"item_id": "item_decor_desk_01",
		"kind": "furniture",
		"title": "茶几",
		"block_id": "in_coffee_table_set",
		"variant": "default",
		"owner_scope": "private",
		"owner_id": "player",
		"location": {"kind": "storage", "owner_id": "player"},
	})
	var r3: Dictionary = ledger.create_item({
		"item_id": "item_decor_lamp_01",
		"kind": "decor",
		"title": "小台灯",
		"block_id": "prop_table_lamp",
		"variant": "default",
		"owner_scope": "private",
		"owner_id": "player",
		"location": {"kind": "backpack", "holder_id": "player", "slot_idx": 0},
	})
	var r4: Dictionary = ledger.create_item({
		"item_id": "item_decor_loaned_01",
		"kind": "furniture",
		"title": "外借椅",
		"block_id": "in_chair_wood",
		"variant": "default",
		"owner_scope": "private",
		"owner_id": "player",
		"loan": {"lender_id": "player", "borrower_id": "clover"},
		"location": {"kind": "storage", "owner_id": "player"},
	})
	var r5: Dictionary = ledger.create_item({
		"item_id": "item_decor_clover_01",
		"kind": "furniture",
		"title": "居民椅",
		"block_id": "in_chair_wood",
		"variant": "default",
		"owner_scope": "private",
		"owner_id": "clover",
		"location": {"kind": "storage", "owner_id": "clover"},
	})
	_check(bool(r1["ok"]) and bool(r2["ok"]) and bool(r3["ok"]) and bool(r4["ok"]) and bool(r5["ok"]), "seeded owned/loaned/other test items")
	_validate_ledger(ledger, "after seeding")

	wb.refresh_formal_shelf()
	var od = wb.get_formal_decor_controller()
	var furn_groups: Array[Dictionary] = od.collect_shelf_groups("furniture")
	var decor_groups: Array[Dictionary] = od.collect_shelf_groups("decor")
	var shelf_item_ids: Array[String] = []
	for fg in furn_groups:
		for iid in fg["item_ids"]:
			shelf_item_ids.append(String(iid))
	for dg in decor_groups:
		for iid2 in dg["item_ids"]:
			shelf_item_ids.append(String(iid2))
	_check("item_decor_chair_01" in shelf_item_ids and "item_decor_desk_01" in shelf_item_ids and "item_decor_lamp_01" in shelf_item_ids, "shelf lists owned storage + backpack items")
	_check(not ("item_decor_loaned_01" in shelf_item_ids) and not ("item_decor_clover_01" in shelf_item_ids), "shelf excludes loaned and non-owned items")

	# -------------------------------------------------------------------------
	# 5. Place from storage -> rotate -> reject store while seated -> store with same item_id
	# -------------------------------------------------------------------------
	_check(wb.formal_select_shelf_item("item_decor_chair_01"), "select owned chair from shelf")
	var place_chair_res: Dictionary = wb.formal_place_selected_at(Vector3(0.5, 0.0, -0.5), 0.0, false)
	await _frames(3)
	await physics_frame
	_check(bool(place_chair_res.get("ok", false)), "place owned chair from storage into cottage")
	_validate_ledger(ledger, "after place chair")
	var chair_it: Dictionary = ledger.get_item("item_decor_chair_01")
	_check(String((chair_it.get("location", {}) as Dictionary).get("kind", "")) == "placed", "chair ledger location updated to placed")
	_check(_count_live_nodes_for_item(loader, "item_decor_chair_01") == 1, "exactly 1 live scene node for placed chair")

	var furn_after_place: Array[Dictionary] = od.collect_shelf_groups("furniture")
	var chair_still_on_shelf := false
	for fg2 in furn_after_place:
		if "item_decor_chair_01" in fg2["item_ids"]:
			chair_still_on_shelf = true
	_check(not chair_still_on_shelf, "placed chair naturally removed from shelf when count hits 0")

	# Rotate placed chair by 45 deg
	var rot_res: Dictionary = wb.formal_rotate_selected(45.0)
	_check(bool(rot_res.get("ok", false)) and is_equal_approx(float(rot_res.get("rot_y", -1.0)), 45.0), "rotate placed owned chair by 45 deg")
	_validate_ledger(ledger, "after rotate chair")
	_check(is_equal_approx(float((ledger.get_item("item_decor_chair_01").get("location", {}) as Dictionary).get("rot_y", -1.0)), 45.0), "ledger records updated rotation 45 deg")

	# Seat clover onto item_decor_chair_01 -> MUST reject move and store!
	var chair_rec: Dictionary = loader.find_record_by_item_id("item_decor_chair_01")
	loader.spawn_or_replace_resident("clover", Vector3(0.5, 0.0, 0.8), g.cam_pitch_deg, g.cam_yaw_deg, "")
	var clover: ValleyResidentActor = g.rpc_daemon._find_resident("clover")
	var seat_info: Dictionary = loader.find_nearest_seat_anchor(chair_rec["node"].global_position, 2.5, true, clover, chair_rec["node"])
	_check(clover != null and bool(seat_info.get("found", false)), "seat clover onto placed owned chair")
	if clover != null and bool(seat_info.get("found", false)):
		clover.sit_at_socket(seat_info, true)
		loader.capability_bus.notify_seat_occupancy(loader, chair_rec["node"], true, clover.char_id)
	await _frames(2)

	var move_while_seated: Dictionary = wb.formal_move_selected(Vector3(1.2, 0.0, -0.5))
	_check(not bool(move_while_seated.get("ok", true)) and String(move_while_seated.get("reason", "")) == "seat_in_use", "reject moving chair while resident is seated")
	var store_while_seated: Dictionary = wb.formal_store_selected()
	_check(not bool(store_while_seated.get("ok", true)) and String(store_while_seated.get("reason", "")) == "seat_in_use", "reject storing chair while resident is seated")
	_validate_ledger(ledger, "after blocked seat_in_use store")

	# Vacate seat -> store chair -> exact same item_id returns to storage!
	loader.interact_with_resident(clover, true)
	await _frames(2)
	var store_chair_ok: Dictionary = wb.formal_store_selected()
	_check(bool(store_chair_ok.get("ok", false)), "store chair succeeds once resident vacates seat")
	_validate_ledger(ledger, "after store chair")
	var chair_stored: Dictionary = ledger.get_item("item_decor_chair_01")
	_check(String(chair_stored.get("item_id", "")) == "item_decor_chair_01" and String((chair_stored.get("location", {}) as Dictionary).get("kind", "")) == "storage", "stored chair preserves exact item_id and returns to storage")
	_check(_count_live_nodes_for_item(loader, "item_decor_chair_01") == 0, "stored chair removed cleanly with zero ghost nodes")

	# -------------------------------------------------------------------------
	# 6. Reject storing table while surface has an item -> allow once cleared -> undo
	# -------------------------------------------------------------------------
	_check(wb.formal_select_shelf_item("item_decor_desk_01"), "select owned coffee table from shelf")
	var place_desk_res: Dictionary = wb.formal_place_selected_at(Vector3(0.5, 0.0, 1.0), 0.0, false)
	await _frames(3)
	await physics_frame
	_check(bool(place_desk_res.get("ok", false)), "place owned coffee table")
	_validate_ledger(ledger, "after place table")
	var desk_uid: String = String(place_desk_res.get("inst_uid", "item_decor_desk_01"))

	# Place surface child onto table
	var surf_child_res: Dictionary = ledger.spawn_item_on_surface(loader, {
		"item_id": "item_decor_surf_cup_01",
		"kind": "decor",
		"title": "茶杯",
		"block_id": "prop_mug_warm",
		"owner_scope": "private",
		"owner_id": "player",
	}, {"host_uid": desk_uid, "plane_id": "tier_0", "local_x": 0.0, "local_z": 0.0})
	_check(bool(surf_child_res.get("ok", false)), "spawn surface item onto owned table")
	_validate_ledger(ledger, "after surface item spawn")

	wb.formal_select_placed_item("item_decor_desk_01")
	var store_nonempty: Dictionary = wb.formal_store_selected()
	_check(not bool(store_nonempty.get("ok", true)) and String(store_nonempty.get("reason", "")) == "surface_not_empty", "reject storing table while surface is non-empty")
	_validate_ledger(ledger, "after rejected surface_not_empty store")

	# Clear surface item -> store table succeeds -> undo restores table!
	var cup_rec: Dictionary = loader.find_record_by_item_id("item_decor_surf_cup_01")
	if not cup_rec.is_empty() and is_instance_valid(cup_rec.get("node", null)):
		loader.remove_block_node(cup_rec["node"] as Node3D)
	ledger.items.erase("item_decor_surf_cup_01")
	_validate_ledger(ledger, "after clearing surface item")

	wb.formal_select_placed_item("item_decor_desk_01")
	var store_desk_ok: Dictionary = wb.formal_store_selected()
	_check(bool(store_desk_ok.get("ok", false)), "store table succeeds after clearing surface")
	_validate_ledger(ledger, "after store table")
	_check(String((ledger.get_item("item_decor_desk_01").get("location", {}) as Dictionary).get("kind", "")) == "storage", "table returned to storage with same item_id")

	var undo_store_res: Dictionary = wb.perform_undo()
	_check(bool(undo_store_res.get("ok", false)), "undo store restores table to world")
	_validate_ledger(ledger, "after undo store")
	_check(String((ledger.get_item("item_decor_desk_01").get("location", {}) as Dictionary).get("kind", "")) == "placed" and _count_live_nodes_for_item(loader, "item_decor_desk_01") == 1, "undo store places exact table back with zero duplicates")

	# -------------------------------------------------------------------------
	# 7. Pure visual lighting preview NEVER mutates solar_hour or last_time_preset
	# -------------------------------------------------------------------------
	var preview_events: Array[Dictionary] = []
	var solar_adjust_count: Array[int] = [0]
	wb.request_visual_light_preview.connect(func(pname: String, phour: float) -> void:
		preview_events.append({"preset": pname, "hour": phour})
		if pname == "clear":
			loader.set_visual_lighting_preview_active(false)
			loader.apply_continuous_lights(0.0, 0.0, loader.last_weather_id, loader.last_sun_dir_to_light, true)
		else:
			var nw: float = 1.0 if pname == "night" else 0.0
			var dw: float = 1.0 if pname == "dusk" else 0.0
			loader.set_visual_lighting_preview_active(true)
			loader.apply_continuous_lights(dw, nw, loader.last_weather_id, loader.last_sun_dir_to_light, true)
	)
	wb.request_adjust_solar_hour.connect(func(_d: float) -> void:
		solar_adjust_count[0] += 1
	)

	var hour_before: float = ws.solar_hour
	var preset_before: int = loader.last_time_preset
	for p_id in ["morning", "day", "dusk", "night"]:
		wb.formal_set_light_preview(p_id)
		_check(is_equal_approx(ws.solar_hour, hour_before), "world_session.solar_hour untouched on light preview " + p_id)
		_check(loader.last_time_preset == preset_before, "scene_loader.last_time_preset untouched on light preview " + p_id)
	_check(solar_adjust_count[0] == 0, "formal lighting preview never emits request_adjust_solar_hour")
	_check(preview_events.size() == 4, "emitted 4 visual preview events")

	wb.set_workbench_open(false)
	await _frames(3)
	_check(not preview_events.is_empty() and String(preview_events.back().get("preset", "")) == "clear" and float(preview_events.back().get("hour", 0.0)) < 0.0, "closing formal workbench emits request_visual_light_preview('clear', -1.0)")
	_check(is_equal_approx(ws.solar_hour, hour_before) and loader.last_time_preset == preset_before, "solar_hour and last_time_preset remain identical after closing workbench")

	g.queue_free()
	await _frames(2)
	_cleanup_temp_slots()
	print("OWNED_DECOR_CHECK %d checks, %d failures" % [checks, failures])
	quit(1 if failures > 0 else 0)
