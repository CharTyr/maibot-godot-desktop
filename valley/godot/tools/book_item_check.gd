extends SceneTree
## Godot --headless --audio-driver Dummy --fixed-fps 30 --path valley/godot --script res://tools/book_item_check.gd -- --volatile-world
## 任务 3 回归：同一本书的 item_id / 归属 / 位置 / 阅读进度、拿起-入包-取出-放回各步重开唯一性、占位失败留原处、同款双书独立进度与 HUD 背包操作。

const Store = preload("res://scripts/valley_world_store.gd")

class FailedStore:
	func save_world(_world: Dictionary) -> Dictionary:
		return {"ok": false, "reason": "test_write_failed"}

const STARTER_ISLAND := "res://starter_world/01_starter_island.json"
const STARTER_COTTAGE := "res://starter_world/02_starter_cottage.json"
const STARTER_BOOK_ID := "item_book_starter_01"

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


func _make_temp_slot(tag: String) -> String:
	var s := "qa_book_%s_%d_%d" % [tag, OS.get_process_id(), Time.get_ticks_usec()]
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


func _spawn_game(slot_override: String = "") -> Control:
	var game = load("res://scenes/main.tscn").instantiate()
	if not slot_override.is_empty():
		game.set("startup_world_slot_override", slot_override)
	root.add_child(game)
	game.autonomy_director.set_enabled(false)
	return game


func _held_id(act: ValleyResidentActor) -> String:
	if act == null or not is_instance_valid(act):
		return ""
	var v: Variant = act.get("held_item_id")
	return String(v) if v is String else ""


func _rpc(game, method: String, params: Dictionary = {}) -> Dictionary:
	return game.rpc_daemon._execute_method({}, method, params)


func _count_item_occurrences(game, item_id: String) -> Dictionary:
	var surface_count := 0
	for rec in game.scene_loader.spawned_records:
		var d: Dictionary = rec.get("data", {})
		if String(d.get("item_id", "")) == item_id:
			surface_count += 1
	var held_count := 0
	for act in game.scene_loader.resident_actors:
		if is_instance_valid(act):
			var hid: Variant = act.get("held_item_id")
			if hid is String and String(hid) == item_id:
				held_count += 1
	var bag_count := 0
	var list_res := _rpc(game, "item.list", {"location_kind": "backpack"})
	if bool(list_res.get("ok", false)):
		for it in list_res.get("items", []):
			if String((it as Dictionary).get("item_id", "")) == item_id:
				bag_count += 1
	return {
		"surface": surface_count,
		"held": held_count,
		"backpack": bag_count,
		"total": surface_count + held_count + bag_count
	}


func _run() -> void:
	root.size = Vector2i(1320, 828)
	var slot := _make_temp_slot("lifecycle")

	# -------------------------------------------------------------------------
	# 1. Fresh formal start has starter book on cottage desk with stable item_id
	# -------------------------------------------------------------------------
	var g := _spawn_game(slot)
	await _frames(8)
	await physics_frame

	# Move clover into cottage so she can hold / stow / place the book
	g.world_session.transfer("clover", STARTER_COTTAGE)
	g.load_scene_by_path(STARTER_COTTAGE)
	await _frames(4)
	var spawn_r: Dictionary = g.scene_loader.spawn_or_replace_resident("clover", Vector3(-1.2, 0.0, 0.2), g.cam_pitch_deg, g.cam_yaw_deg, "")
	_check(bool(spawn_r.get("ok", false)), "place clover in starter cottage")
	await _frames(4)

	var get0 := _rpc(g, "item.get", {"item_id": STARTER_BOOK_ID})
	_check(bool(get0.get("ok", false)), "starter book exists in item ledger")
	var book0: Dictionary = get0.get("item", {}) if get0.get("item", null) is Dictionary else {}
	_check(String(book0.get("item_id", "")) == STARTER_BOOK_ID, "starter book has stable item_id")
	_check(String(book0.get("owner_id", "")) == "clover", "starter book belongs to clover")
	var loc0: Dictionary = book0.get("location", {}) if book0.get("location", null) is Dictionary else {}
	_check(String(loc0.get("kind", "")) == "world_surface" and String(loc0.get("host_uid", "")) == "cottage_reading_desk", "starter book sits on cottage reading desk")
	var occ0 := _count_item_occurrences(g, STARTER_BOOK_ID)
	_check(occ0.surface == 1 and occ0.held == 0 and occ0.backpack == 0 and occ0.total == 1, "initial starter book appears exactly once on desk")

	# -------------------------------------------------------------------------
	# 2. Pick up from desk -> set progress -> save -> restart -> only 1 copy (held)
	# -------------------------------------------------------------------------
	var pick_res := _rpc(g, "item.pickup", {"char_id": "clover", "item_id": STARTER_BOOK_ID, "to_hand": true})
	_check(bool(pick_res.get("ok", false)), "pick up starter book from desk to hand")
	var clover: ValleyResidentActor = g.rpc_daemon._find_resident("clover")
	_check(clover != null and clover.equipped_prop_id == "book" and _held_id(clover) == STARTER_BOOK_ID, "handheld appearance points to starter book item_id")
	var occ_held := _count_item_occurrences(g, STARTER_BOOK_ID)
	_check(occ_held.surface == 0 and occ_held.held == 1 and occ_held.backpack == 0 and occ_held.total == 1, "after pickup only 1 copy exists (in hand)")

	var prog1 := _rpc(g, "item.set_reading_progress", {"item_id": STARTER_BOOK_ID, "progress": 0.35, "reader_id": "clover"})
	_check(bool(prog1.get("ok", false)) and absf(float((prog1.get("item", {}) as Dictionary).get("state", {}).get("reading_progress", -1.0)) - 0.35) < 0.001, "update reading progress on starter book")
	_check(bool(g.save_world().get("ok", false)), "save after pickup")
	g.queue_free()
	await _frames(5)

	g = _spawn_game(slot)
	await _frames(8)
	await physics_frame
	clover = g.rpc_daemon._find_resident("clover")
	var occ_held_reload := _count_item_occurrences(g, STARTER_BOOK_ID)
	_check(g.scene_loader.current_scene_path == STARTER_COTTAGE, "reload after pickup restores cottage")
	_check(occ_held_reload.surface == 0 and occ_held_reload.held == 1 and occ_held_reload.backpack == 0 and occ_held_reload.total == 1, "after pickup reload still only 1 copy (held)")
	_check(clover != null and clover.equipped_prop_id == "book" and _held_id(clover) == STARTER_BOOK_ID, "reload restores handheld book appearance and item_id")
	var get_held := _rpc(g, "item.get", {"item_id": STARTER_BOOK_ID})
	_check(absf(float((get_held.get("item", {}) as Dictionary).get("state", {}).get("reading_progress", -1.0)) - 0.35) < 0.001, "reload preserves reading progress while held")

	# -------------------------------------------------------------------------
	# 3. Stow held book into backpack -> save -> restart -> only 1 copy (backpack)
	# -------------------------------------------------------------------------
	var stow_res := _rpc(g, "item.stow", {"char_id": "clover", "item_id": STARTER_BOOK_ID})
	_check(bool(stow_res.get("ok", false)), "stow held book into backpack")
	var occ_bag := _count_item_occurrences(g, STARTER_BOOK_ID)
	_check(occ_bag.surface == 0 and occ_bag.held == 0 and occ_bag.backpack == 1 and occ_bag.total == 1, "after stow only 1 copy exists (in backpack)")
	_check(clover.equipped_prop_id == "" and _held_id(clover) == "", "hand cleared after stowing book")
	_check(bool(g.save_world().get("ok", false)), "save after stow")
	g.queue_free()
	await _frames(5)

	g = _spawn_game(slot)
	await _frames(8)
	await physics_frame
	clover = g.rpc_daemon._find_resident("clover")
	var occ_bag_reload := _count_item_occurrences(g, STARTER_BOOK_ID)
	_check(occ_bag_reload.surface == 0 and occ_bag_reload.held == 0 and occ_bag_reload.backpack == 1 and occ_bag_reload.total == 1, "after stow reload still only 1 copy (backpack)")
	_check(clover != null and clover.equipped_prop_id == "" and _held_id(clover) == "", "reload keeps hand empty when book is in backpack")

	# Attempt placing directly from backpack onto OCCUPIED lamp spot -> must fail & stay in backpack
	var fail_bag_place := _rpc(g, "item.place_on_surface", {
		"char_id": "clover",
		"item_id": STARTER_BOOK_ID,
		"host_uid": "cottage_reading_desk",
		"plane_id": "tier_0",
		"local_x": -0.92,
		"local_z": -0.17
	})
	_check(not bool(fail_bag_place.get("ok", true)) and String(fail_bag_place.get("reason", "")) == "surface_occupied", "placing from backpack onto occupied lamp spot fails")
	var occ_after_bag_fail := _count_item_occurrences(g, STARTER_BOOK_ID)
	_check(occ_after_bag_fail.backpack == 1 and occ_after_bag_fail.surface == 0 and occ_after_bag_fail.total == 1, "failed backpack placement keeps book in backpack")

	# -------------------------------------------------------------------------
	# 4. Take out of backpack -> occupied spot fails -> place on free spot -> save -> restart
	# -------------------------------------------------------------------------
	var take_res := _rpc(g, "item.take_from_backpack", {"char_id": "clover", "item_id": STARTER_BOOK_ID})
	_check(bool(take_res.get("ok", false)), "take book from backpack to hand")
	_check(clover.equipped_prop_id == "book" and _held_id(clover) == STARTER_BOOK_ID, "taken book appears in hand with same item_id")

	# Attempt placing from hand onto OCCUPIED lamp spot -> must fail & stay in hand
	var fail_hand_place := _rpc(g, "item.place_on_surface", {
		"char_id": "clover",
		"item_id": STARTER_BOOK_ID,
		"host_uid": "cottage_reading_desk",
		"plane_id": "tier_0",
		"local_x": -0.90,
		"local_z": -0.15
	})
	_check(not bool(fail_hand_place.get("ok", true)) and String(fail_hand_place.get("reason", "")) == "surface_occupied", "placing from hand onto occupied desk spot fails")
	var occ_after_hand_fail := _count_item_occurrences(g, STARTER_BOOK_ID)
	_check(occ_after_hand_fail.held == 1 and occ_after_hand_fail.surface == 0 and occ_after_hand_fail.total == 1, "failed hand placement leaves book in hand")

	# Place back on clear desk spot
	var place_ok := _rpc(g, "item.place_on_surface", {
		"char_id": "clover",
		"item_id": STARTER_BOOK_ID,
		"host_uid": "cottage_reading_desk",
		"plane_id": "tier_0",
		"local_x": 0.25,
		"local_z": 0.06,
		"rot_y_rel": 10.0
	})
	_check(bool(place_ok.get("ok", false)), "place book back on clear desk spot")
	var occ_placed := _count_item_occurrences(g, STARTER_BOOK_ID)
	_check(occ_placed.surface == 1 and occ_placed.held == 0 and occ_placed.backpack == 0 and occ_placed.total == 1, "after placement only 1 copy exists (on desk)")
	_check(clover.equipped_prop_id == "" and _held_id(clover) == "", "hand cleared after placing book back")
	_check(bool(g.save_world().get("ok", false)), "save after placing back")
	g.queue_free()
	await _frames(5)

	g = _spawn_game(slot)
	await _frames(8)
	await physics_frame
	var occ_placed_reload := _count_item_occurrences(g, STARTER_BOOK_ID)
	_check(occ_placed_reload.surface == 1 and occ_placed_reload.held == 0 and occ_placed_reload.backpack == 0 and occ_placed_reload.total == 1, "after place-back reload still only 1 copy (on desk)")

	# -------------------------------------------------------------------------
	# 5. Add a SECOND identical book -> operate on only one -> progress stays independent
	# -------------------------------------------------------------------------
	var spawn_b := _rpc(g, "item.spawn_on_surface", {
		"kind": "book",
		"title": "山谷植物志",
		"block_id": "prop_book_stack",
		"variant": "default",
		"owner_scope": "private",
		"owner_id": "clover",
		"host_uid": "cottage_reading_desk",
		"plane_id": "tier_0",
		"local_x": 0.92,
		"local_z": 0.06,
		"rot_y_rel": -8.0
	})
	_check(bool(spawn_b.get("ok", false)), "spawn second identical book on same desk")
	var book_b_id := String((spawn_b.get("item", {}) as Dictionary).get("item_id", ""))
	_check(not book_b_id.is_empty() and book_b_id != STARTER_BOOK_ID, "second identical book receives distinct item_id")

	# Pick up ONLY book B, update ONLY book B's progress to 0.80, stow ONLY book B
	_check(bool(_rpc(g, "item.pickup", {"char_id": "clover", "item_id": book_b_id, "to_hand": true}).get("ok", false)), "pick up only second book")
	_check(bool(_rpc(g, "item.set_reading_progress", {"item_id": book_b_id, "progress": 0.80, "reader_id": "clover"}).get("ok", false)), "set second book progress to 0.80")
	_check(bool(_rpc(g, "item.stow", {"char_id": "clover", "item_id": book_b_id}).get("ok", false)), "stow only second book into backpack")

	var occ_a_now := _count_item_occurrences(g, STARTER_BOOK_ID)
	var occ_b_now := _count_item_occurrences(g, book_b_id)
	_check(occ_a_now.surface == 1 and occ_a_now.total == 1, "first book untouched on desk while second book moved")
	_check(occ_b_now.backpack == 1 and occ_b_now.surface == 0 and occ_b_now.total == 1, "second book cleanly in backpack")
	var prog_a_now := float((_rpc(g, "item.get", {"item_id": STARTER_BOOK_ID}).get("item", {}) as Dictionary).get("state", {}).get("reading_progress", -1.0))
	var prog_b_now := float((_rpc(g, "item.get", {"item_id": book_b_id}).get("item", {}) as Dictionary).get("state", {}).get("reading_progress", -1.0))
	_check(absf(prog_a_now - 0.35) < 0.001 and absf(prog_b_now - 0.80) < 0.001, "two identical books keep independent reading progress")

	# Check HUD Backpack tab renders both books distinctly and allows real UI click on one item
	var hud: ValleyPocketHud = g.pocket_hud
	clover = g.rpc_daemon._find_resident("clover")
	hud.set_resident_card_open(true, clover)
	await _frames(6)
	_check(hud.res_tab_btns.size() >= 4, "resident card has 4th backpack tab")
	if hud.res_tab_btns.size() >= 4:
		await _click_control(hud.res_tab_btns[3])
		await _frames(4)
		var bag_box: Variant = hud.get("res_bag_vbox")
		_check(bag_box is VBoxContainer and (bag_box as VBoxContainer).get_child_count() >= 2, "backpack tab renders backpack and nearby surface items")
	hud.set_resident_card_open(false)

	# Save and reload with both identical books
	_check(bool(g.save_world().get("ok", false)), "save with two identical books")
	g.queue_free()
	await _frames(5)

	g = _spawn_game(slot)
	await _frames(8)
	await physics_frame
	var prog_a_re := float((_rpc(g, "item.get", {"item_id": STARTER_BOOK_ID}).get("item", {}) as Dictionary).get("state", {}).get("reading_progress", -1.0))
	var prog_b_re := float((_rpc(g, "item.get", {"item_id": book_b_id}).get("item", {}) as Dictionary).get("state", {}).get("reading_progress", -1.0))
	var occ_a_re := _count_item_occurrences(g, STARTER_BOOK_ID)
	var occ_b_re := _count_item_occurrences(g, book_b_id)
	_check(occ_a_re.surface == 1 and occ_a_re.total == 1, "reload preserves first book on desk")
	_check(occ_b_re.backpack == 1 and occ_b_re.total == 1, "reload preserves second book in backpack")
	_check(absf(prog_a_re - 0.35) < 0.001 and absf(prog_b_re - 0.80) < 0.001, "reload preserves independent progress on both identical books")

	# -------------------------------------------------------------------------
	# 6. Write failure rolls back ledger + live surface + handheld prop, retry succeeds
	# -------------------------------------------------------------------------
	var real_store = g.world_session.store
	g.world_session.store = FailedStore.new()
	var fail_pick := _rpc(g, "item.pickup", {"char_id": "clover", "item_id": STARTER_BOOK_ID, "to_hand": true})
	_check(not bool(fail_pick.get("ok", true)) and String(fail_pick.get("reason", "")) == "test_write_failed", "write failure rejects pickup")
	var occ_rb := _count_item_occurrences(g, STARTER_BOOK_ID)
	clover = g.rpc_daemon._find_resident("clover")
	_check(occ_rb.surface == 1 and occ_rb.held == 0 and occ_rb.total == 1 and _held_id(clover) == "", "write failure rolls back desk block and clears hand")
	g.world_session.store = real_store
	var retry_pick := _rpc(g, "item.pickup", {"char_id": "clover", "item_id": STARTER_BOOK_ID, "to_hand": true})
	_check(bool(retry_pick.get("ok", false)) and bool(retry_pick.get("durable", false)), "retry pickup succeeds durably after store restored")
	_check(bool(_rpc(g, "item.place_on_surface", {
		"char_id": "clover",
		"item_id": STARTER_BOOK_ID,
		"host_uid": "cottage_reading_desk",
		"plane_id": "tier_0",
		"local_x": 0.25,
		"local_z": 0.06,
		"rot_y_rel": 10.0
	}).get("ok", false)), "return book to desk after retry check")

	# -------------------------------------------------------------------------
	# 6b. Pocket backpack (5x4 = 20 one-item-per-slot): move, swap, sort & modal
	# -------------------------------------------------------------------------
	var extra_specs: Array[Dictionary] = [
		{"id": "item_cup_01", "kind": "drink", "title": "木盘茶壶双杯", "block_id": "prop_teapot_cups", "slot": 2},
		{"id": "item_lamp_01", "kind": "lamp", "title": "黄铜桌面小台灯", "block_id": "prop_table_lamp", "slot": 5},
		{"id": "item_basket_01", "kind": "container", "title": "欧包果酱竹篮", "block_id": "prop_bread_basket", "slot": 10},
	]
	for sp in extra_specs:
		var spawned := _rpc(g, "item.spawn_on_surface", {
			"item_id": sp["id"],
			"kind": sp["kind"],
			"title": sp["title"],
			"block_id": sp["block_id"],
			"owner_scope": "private",
			"owner_id": "clover",
			"host_uid": "cottage_reading_desk",
			"plane_id": "tier_0",
			"local_x": 0.95,
			"local_z": 0.06,
		})
		_check(bool(spawned.get("ok", false)), "spawn pocket test item " + String(sp["id"]))
		var picked := _rpc(g, "item.pickup", {
			"char_id": "clover",
			"item_id": sp["id"],
			"to_hand": false,
			"slot_idx": sp["slot"],
		})
		_check(bool(picked.get("ok", false)), "pack item into exact pocket slot " + String(sp["id"]))

	# Reject out-of-range slot (>= 20)
	var oob_mv := _rpc(g, "item.move_in_backpack", {
		"char_id": "clover", "item_id": book_b_id, "slot_idx": 25
	})
	_check(not bool(oob_mv.get("ok", true)) and String(oob_mv.get("reason", "")) == "invalid_slot", "reject out-of-range pocket slot")

	# Move book_b to empty slot 7, then swap with lamp at slot 5
	var mv_empty := _rpc(g, "item.move_in_backpack", {
		"char_id": "clover", "item_id": book_b_id, "slot_idx": 7
	})
	_check(bool(mv_empty.get("ok", false)) and int((mv_empty.get("item", {}) as Dictionary).get("location", {}).get("slot_idx", -1)) == 7, "move item to empty pocket slot 7")
	var mv_swap := _rpc(g, "item.move_in_backpack", {
		"char_id": "clover", "item_id": book_b_id, "slot_idx": 5
	})
	_check(bool(mv_swap.get("ok", false)) and String(mv_swap.get("swapped_item_id", "")) == "item_lamp_01", "swap pocket slots cleanly")
	var lamp_after_swap: Dictionary = _rpc(g, "item.get", {"item_id": "item_lamp_01"}).get("item", {})
	_check(int(lamp_after_swap.get("location", {}).get("slot_idx", -1)) == 7, "swapped item lands in original slot 7")

	# Open pocket backpack modal UI and verify 5x4 occupancy
	g.pocket_hud.open_modal("backpack")
	await _frames(6)
	_check(g.pocket_hud.active_modal == "backpack" and g.pocket_hud.backpack_modal.visible, "open 5x4 pocket backpack modal")
	var bag_stats: Dictionary = g.world_session.item_ledger.get_backpack_occupancy_stats("clover")
	_check(int(bag_stats.get("used_slots", 0)) == 4 and int(bag_stats.get("total_slots", 0)) == 20, "pocket occupancy tracks 4/20 slots")
	g.pocket_hud.open_modal("")
	await _frames(4)

	# Auto-sort compacts items cleanly into slots 0..3
	var sorted_res := _rpc(g, "item.sort_backpack", {"char_id": "clover"})
	_check(bool(sorted_res.get("ok", false)), "auto_sort_backpack succeeds")
	var sorted_bag: Array[Dictionary] = g.world_session.item_ledger.get_backpack_items_for("clover")
	var compact_ok := sorted_bag.size() == 4
	for idx in range(sorted_bag.size()):
		if int((sorted_bag[idx].get("location", {}) as Dictionary).get("slot_idx", -1)) != idx:
			compact_ok = false
	_check(compact_ok, "auto_sort compacts items into slots 0..3")

	# Reload preserves all 4 pocket slots
	g.queue_free()
	await _frames(5)
	g = _spawn_game(slot)
	await _frames(8)
	await physics_frame
	var bag_stats_re: Dictionary = g.world_session.item_ledger.get_backpack_occupancy_stats("clover")
	_check(int(bag_stats_re.get("used_slots", 0)) == 4 and int(bag_stats_re.get("total_slots", 0)) == 20, "reload preserves all 4 pocket items")

	# -------------------------------------------------------------------------
	# 7. Guest scene isolation & store validation of corrupt items
	# -------------------------------------------------------------------------
	var guest_bundle: Dictionary = g.call("_build_visited_atelier_guest_home_bundle")
	_check(bool(g.visit_home_bundle_dict(guest_bundle).get("ok", false)), "enter guest bundle")
	await _frames(4)
	var guest_pick := _rpc(g, "item.pickup", {"char_id": "clover", "item_id": STARTER_BOOK_ID})
	_check(not bool(guest_pick.get("ok", true)) and String(guest_pick.get("reason", "")) == "guest_world", "guest scene rejects item pickup")
	g.queue_free()
	await _frames(4)

	# Store rejects invalid items structure (duplicate held holder)
	var bad_slot := _make_temp_slot("bad_items")
	var bad_store := Store.new("user://worlds/" + bad_slot)
	var bad_world := {
		"active_scene": STARTER_COTTAGE,
		"solar_hour": 10.5,
		"scenes": {},
		"residents": {},
		"settlements": {},
		"items": {
			"b1": {
				"item_id": "b1", "kind": "book", "title": "A", "block_id": "prop_book_stack", "handheld_prop": "book",
				"location": {"kind": "held", "holder_id": "clover"}, "state": {"reading_progress": 0.1}
			},
			"b2": {
				"item_id": "b2", "kind": "book", "title": "B", "block_id": "prop_book_stack", "handheld_prop": "book",
				"location": {"kind": "held", "holder_id": "clover"}, "state": {"reading_progress": 0.2}
			}
		}
	}
	var bad_save := bad_store.save_world(bad_world)
	_check(not bool(bad_save.get("ok", true)), "world store rejects duplicate held items for same resident")

	_cleanup_temp_slots()
	print("BOOK_ITEM checks=", checks, " failures=", failures)
	quit(1 if failures else 0)
