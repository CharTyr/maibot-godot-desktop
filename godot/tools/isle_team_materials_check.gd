extends SceneTree
## Standalone Temporary-HOME Regression Suite for Temporary Team Crafting & Cooking Materials.
##
## Verifies every contract across IsleDiy, IsleCustomWoodcraft, IsleDiyModal, IsleWoodcraftStudioModal,
## and IsleKernel local workbench / stove paths:
##   1. DIY priority: self pockets -> helper pockets -> main resident's home storage; zero duplication;
##      preview counts, [可制] filter, max_craftable, and actual deduction stay 100% aligned.
##   2. Cooking priority (standard + freeform procedural cooking): self pockets -> helper pockets ->
##      main resident's home fridge -> main resident's home storage; works island-wide (including indoors
##      at home stove while helper is outdoors); propagates provenance & 0 G harbor_gift taint.
##   3. Strict protection guards: never touches locked/protected/keepsake/personal/gift slots, equipped
##      slots, money/wallets/bells_bags/tickets, tools (e.g. tool_flimsy_axe), or non-participant residents.
##   4. Full-pocket consistency & output ownership (成品归主控):
##      - Controlled resident with home == null (Partner controlled, Clover helper): full pocket rejects
##        with pocket_full when helper supplies all inputs (never spills into helper's pocket or helper's
##        home); succeeds when controlled resident's own consumed slot frees space or stackable output
##        merges (and blocks 0 G harbor_gift merge into non-gift stack).
##      - Controlled resident with home != null: full pocket overflows cleanly to controlled resident's
##        own home storage/fridge, never to helper.
##   5. Atomic disk-fault transaction rollback across main pockets, helper pockets, home storage/fridge,
##      diy counters & custom_recipes (`_test_fail_before_rename = true`).
##   6. Woodcraft Studio (`IsleCustomWoodcraft` + `IsleWoodcraftStudioModal` + `_on_diy_custom_craft`)
##      uses self pockets -> helper pockets with locked/full-pocket protection and output to hero.
##   7. Strictly player local workbench only: Agent Gateway (`_exec_craft_diy`) & offline autonomy
##      (`IsleHousekeeping`) NEVER access helper materials even while temporary teaming is active;
##      ending team / leaving main island immediately revokes helper material access in UI & engine.
##   8. Dual-resolution (`1320x828`, `540x360`, `440x276`) IsleDiyModal layout sanity with active helper.

const IsleKernelScript = preload("res://scripts/isle/core/isle_kernel.gd")
const IsleContentDBScript = preload("res://scripts/isle/core/isle_content_db.gd")
const IslePocketsScript = preload("res://scripts/isle/player/isle_pockets.gd")
const IsleDiyScript = preload("res://scripts/isle/activities/isle_diy.gd")
const IsleCustomWoodcraftScript = preload("res://scripts/isle/activities/isle_custom_woodcraft.gd")
const IsleProceduralCookingScript = preload("res://scripts/isle/activities/isle_procedural_cooking.gd")
const IsleHousekeepingScript = preload("res://scripts/isle/agents/isle_housekeeping.gd")
const IsleOnboardingScript = preload("res://scripts/isle/facilities/isle_onboarding.gd")
const MakerScript = preload("res://scripts/valley_character_maker.gd")

var _pass: int = 0
var _fail: int = 0
var _failures: Array[String] = []


func _assert(cond: bool, label: String, detail: Variant = "") -> void:
	if cond:
		_pass += 1
	else:
		_fail += 1
		var msg := ("%s (%s)" % [label, str(detail)]) if not str(detail).is_empty() else label
		_failures.append(msg)
		printerr("  [FAIL] %s" % msg)


func _initialize() -> void:
	call_deferred("_run")


func _clear_pockets(pk: IslePocketsScript) -> void:
	if pk == null:
		return
	for i in range(pk.slots.size()):
		pk.edit_slots()[i] = {}
	pk.equipped_slot = -1


func _count_storage(home_obj: Variant, item_id: String) -> int:
	if home_obj == null:
		return 0
	var tot := 0
	for st in (home_obj.storage_items as Array):
		if st is Dictionary and String((st as Dictionary).get("id", "")) == item_id:
			tot += int((st as Dictionary).get("qty", 0))
	return tot


func _count_fridge(home_obj: Variant, item_id: String) -> int:
	if home_obj == null:
		return 0
	var tot := 0
	for ft in (home_obj.fridge_items as Array):
		if ft is Dictionary and String((ft as Dictionary).get("id", "")) == item_id:
			tot += int((ft as Dictionary).get("qty", 0))
	return tot


func _place_actor_near_world(k: Node, cid: String, pos: Vector3) -> void:
	var act: Variant = k.get_resident_actor(cid)
	if act != null and is_instance_valid(act):
		act.current_anchor_pos = pos
		act.position = pos


func _sample_recipe(seed_idx: int) -> Dictionary:
	return MakerScript.read_recipe(MakerScript.from_seed(seed_idx, true))


func _run() -> void:
	print("=== MaiValley Temporary Team Crafting & Cooking Materials Check ===")
	var tmp_root := "user://isle_team_mat_test_%d_%d" % [int(Time.get_unix_time_from_system()), OS.get_process_id()]
	var k := IsleKernelScript.new()
	root.add_child(k)
	var bres: Dictionary = k.boot(null, PackedStringArray([
		"--isle-slot=team_mat",
		"--isle-seed=20260808",
		"--isle-sim-utc=1781488800",
		"--no-resident-gateway",
	]), tmp_root)
	_assert(bool(bres.get("ok", false)), "0.1 Kernel boots cleanly in isolated temp dir", bres)
	k.set_process(false)
	if k.player_controller != null:
		k.player_controller.set_process(false)
	k.ui_root.onboarding_ui.chosen_lake = true
	k._on_checkin_completed("麦麦", "clover", "north", 1)
	k.ui_root.dialogue.close_dialogue()
	if k.villagers.cabin_pending:
		var cb_r: Dictionary = k._do_place_partner_cabin(k.tile_map.get_plaza_cabin_cell(), false)
		_assert(bool(cb_r.get("ok", false)), "0.2 Partner cabin placed on plaza", cb_r)
	var tent_site: Vector2i = k._find_pitch_tent_site_near_player()
	if tent_site.x < 0:
		tent_site = IsleOnboardingScript.find_starter_site(k.tile_map)
	_assert(tent_site.x >= 0 and k._do_pitch_tent(tent_site), "0.3 Player tent pitched for active homestead")
	await process_frame
	if k.autonomy.is_partner_in_cabin("starter_uchi"):
		k.autonomy.emerge_partner_from_cabin("starter_uchi", k.world_props, 0.0)
	var cr3: Dictionary = k.create_resident("阿蓝", _sample_recipe(3), "classic", "home_clover")
	_assert(bool(cr3.get("ok", false)), "0.4 Third playable resident created as non-participant control", cr3)
	var bystander_cid := String(cr3.get("char_id", ""))
	_assert(not bystander_cid.is_empty(), "0.5 Third resident has valid cid", bystander_cid)

	var db: IsleContentDBScript = k.db
	k.diy.unlock_chef_recipes(db, k.nook_miles)

	# Ensure player explicitly controls clover and place outdoor workbench + stove near plaza.
	var tk0: Dictionary = k.take_player_control("clover")
	_assert(bool(tk0.get("ok", false)) and k.controlled_cid == "clover", "0.6 Player explicitly controls clover", tk0)
	var po: Vector2i = k.tile_map.get_plaza_origin()
	var wb_cell := Vector2i(-1, -1)
	var stove_cell := Vector2i(-1, -1)
	for dz in range(-6, 7):
		for dx in range(-6, 7):
			var cc := po + Vector2i(dx, dz)
			if k.tile_map.in_bounds(cc.x, cc.y) and k.tile_map.get_walkable_land(cc.x, cc.y) and k.tile_map.get_any_placement_at(cc.x, cc.y).is_empty():
				if wb_cell.x < 0:
					wb_cell = cc
				elif stove_cell.x < 0 and cc != wb_cell:
					stove_cell = cc
					break
		if stove_cell.x >= 0:
			break
	_assert(wb_cell.x >= 0 and stove_cell.x >= 0, "0.7 Found free cells near plaza for outdoor workbench and stove")
	k.tile_map.add_placement({
		"id": "team_test_wb_out",
		"kind": "furniture",
		"item_id": "furn_diy_workbench",
		"cx": wb_cell.x,
		"cz": wb_cell.y,
		"w": 1,
		"h": 1,
		"blocking": true,
		"meta": {},
	})
	k.tile_map.add_placement({
		"id": "team_test_stove_out",
		"kind": "furniture",
		"item_id": "furn_kitchen_stove",
		"cx": stove_cell.x,
		"cz": stove_cell.y,
		"w": 1,
		"h": 1,
		"blocking": true,
		"meta": {},
	})
	var wb_world: Vector3 = k.tile_map.cell_center_world(wb_cell.x, wb_cell.y)
	var stove_world: Vector3 = k.tile_map.cell_center_world(stove_cell.x, stove_cell.y)
	_place_actor_near_world(k, "clover", wb_world + Vector3(0.0, 0.0, 1.0))

	# Activate temporary team: clover (leader) + starter_uchi (helper), bystander = res_000001
	var help_r: Dictionary = k.request_resident_help("starter_uchi")
	_assert(bool(help_r.get("ok", false)) and k.resident_helper_cid() == "starter_uchi", "0.8 Temporary team activates with starter_uchi helper", [help_r, k.resident_helper_cid()])

	var pk_clover: IslePocketsScript = k.get_resident_pockets("clover")
	var pk_helper: IslePocketsScript = k.get_resident_pockets("starter_uchi")
	var pk_bystander: IslePocketsScript = k.get_resident_pockets(bystander_cid)

	# ==========================================================================
	# 1. DIY Priority (Self -> Helper -> Home Storage), Preview & Max Consistency
	# ==========================================================================
	_clear_pockets(pk_clover)
	_clear_pockets(pk_helper)
	_clear_pockets(pk_bystander)
	k.home.edit_storage().clear()
	k.home.fridge_items.clear()

	pk_clover.add_item("wood_normal", 4)
	pk_helper.add_item("wood_normal", 5)
	k.home.edit_storage().append({"id": "wood_normal", "qty": 9, "durability": 0, "variant": "", "meta": {}})
	pk_bystander.add_item("wood_normal", 30)

	k.ui_root.open_diy(true, "housewares", "workbench")
	var diy_modal = k.ui_root.diy_modal
	_assert(diy_modal.is_open, "1.1 DIY modal opens at workbench")
	_assert(diy_modal.get_preview_unlocked_count("wood_normal") == 18, "1.2 Preview counts self(4)+helper(5)+storage(9)=18 and ignores bystander(30)", diy_modal.get_preview_unlocked_count("wood_normal"))
	_assert(diy_modal.get_max_craftable("diy_wooden_chair") == 3, "1.3 Max craftable matches 18/6=3", diy_modal.get_max_craftable("diy_wooden_chair"))
	_assert(bool(diy_modal._cached_can_craft.get("diy_wooden_chair", false)), "1.4 Craftable cache marks diy_wooden_chair ready")

	# Craft 1st chair (cost 6): should deduct 4 from self, 2 from helper, 0 from home storage!
	k._on_diy_craft("diy_wooden_chair", 1)
	_assert(pk_clover.count_item("wood_normal") == 0, "1.5 Self wood depleted first (4->0)", pk_clover.count_item("wood_normal"))
	_assert(pk_helper.count_item("wood_normal") == 3, "1.6 Helper wood deducted second (5->3)", pk_helper.count_item("wood_normal"))
	_assert(_count_storage(k.home, "wood_normal") == 9, "1.7 Home storage untouched while self+helper suffice (still 9)", _count_storage(k.home, "wood_normal"))
	_assert(pk_bystander.count_item("wood_normal") == 30, "1.8 Non-participant wood untouched (still 30)", pk_bystander.count_item("wood_normal"))
	_assert(pk_clover.count_item("furn_wooden_chair") == 1 and pk_helper.count_item("furn_wooden_chair") == 0, "1.9 Crafted chair belongs strictly to primary controlled resident", [pk_clover.count_item("furn_wooden_chair"), pk_helper.count_item("furn_wooden_chair")])
	_assert(diy_modal.get_preview_unlocked_count("wood_normal") == 12 and diy_modal.get_max_craftable("diy_wooden_chair") == 2, "1.10 Modal preview & max_craftable refresh to 12 wood / max 2", [diy_modal.get_preview_unlocked_count("wood_normal"), diy_modal.get_max_craftable("diy_wooden_chair")])

	# Batch craft remaining 2 chairs (cost 12): should finish helper(3->0) then storage(9->0)!
	k._on_diy_craft("diy_wooden_chair", 2)
	_assert(pk_helper.count_item("wood_normal") == 0, "1.11 Helper wood consumed before storage (3->0)", pk_helper.count_item("wood_normal"))
	_assert(_count_storage(k.home, "wood_normal") == 0, "1.12 Home storage consumed third (9->0)", _count_storage(k.home, "wood_normal"))
	_assert(pk_bystander.count_item("wood_normal") == 30, "1.13 Non-participant still untouched (30)", pk_bystander.count_item("wood_normal"))
	_assert(pk_clover.count_item("furn_wooden_chair") == 3, "1.14 Total crafted chairs conserved at 3 (zero duplication)", pk_clover.count_item("furn_wooden_chair"))
	_assert(diy_modal.get_max_craftable("diy_wooden_chair") == 0, "1.15 Max craftable drops to 0 after depletion", diy_modal.get_max_craftable("diy_wooden_chair"))
	diy_modal.close_modal()

	# ==========================================================================
	# 2. Cooking Priority (Self -> Helper -> Fridge -> Storage), Island-Wide Indoors,
	#    Freeform Procedural Cooking, Provenance & 0 G Harbor Gift Taint
	# ==========================================================================
	_clear_pockets(pk_clover)
	_clear_pockets(pk_helper)
	_clear_pockets(pk_bystander)
	k.home.edit_storage().clear()
	k.home.fridge_items.clear()

	# Place a stove inside clover's home and enter home while helper stays outdoors -> tests 家园全域!
	var main_items: Array = (k.home.rooms["main"] as Dictionary).get("items", []) as Array
	var indoor_stove_uid := "team_indoor_stove_1"
	main_items.append({"uid": indoor_stove_uid, "id": "furn_kitchen_stove", "x": 1.0, "z": 0.0, "rot": 0, "variant": "", "meta": {}})
	k.enter_player_home("main", "home_clover")
	await process_frame
	var stove_ent: Dictionary = k.interior_stage.get_furniture_entry(indoor_stove_uid)
	_assert(k.is_interior_active() and not stove_ent.is_empty(), "2.1 Clover entered home_clover with indoor stove while helper remains outdoors", stove_ent)
	var st_in_pos: Vector3 = stove_ent.get("world_pos", Vector3.ZERO) as Vector3
	_place_actor_near_world(k, "clover", st_in_pos + Vector3(0.0, 0.0, 1.0))
	_assert(k.resident_helper_cid() == "starter_uchi", "2.2 Temporary helper remains active indoors (家园全域)", k.resident_helper_cid())

	# Recipe: diy_cook_carrot_potage needs crop_carrot: 2, food_flour: 1
	pk_clover.add_item("crop_carrot", 1)
	pk_helper.add_item("crop_carrot", 1)
	pk_helper.add_item("food_flour", 1)
	k.home.fridge_items.append({"id": "crop_carrot", "qty": 2, "durability": 0, "variant": "", "meta": {}})
	k.home.edit_storage().append({"id": "crop_carrot", "qty": 2, "durability": 0, "variant": "", "meta": {}})
	k.home.edit_storage().append({"id": "food_flour", "qty": 2, "durability": 0, "variant": "", "meta": {}})
	pk_bystander.add_item("crop_carrot", 10)
	pk_bystander.add_item("food_flour", 10)

	k.ui_root.open_diy(true, "cooking_book", "stove")
	_assert(diy_modal.get_preview_unlocked_count("crop_carrot") == 6, "2.3 Stove preview aggregates self(1)+helper(1)+fridge(2)+storage(2)=6", diy_modal.get_preview_unlocked_count("crop_carrot"))
	_assert(diy_modal.get_preview_unlocked_count("food_flour") == 3, "2.4 Stove preview aggregates helper(1)+storage(2)=3", diy_modal.get_preview_unlocked_count("food_flour"))
	_assert(diy_modal.get_max_craftable("diy_cook_carrot_potage") == 3, "2.5 Max cookable potage = 3", diy_modal.get_max_craftable("diy_cook_carrot_potage"))

	# Cook #1: self carrot(1->0), helper carrot(1->0) + helper flour(1->0); fridge & storage untouched!
	k._on_diy_craft("diy_cook_carrot_potage", 1)
	_assert(pk_clover.count_item("crop_carrot") == 0 and pk_helper.count_item("crop_carrot") == 0 and pk_helper.count_item("food_flour") == 0, "2.6 Cook #1 drains self then helper first")
	_assert(_count_fridge(k.home, "crop_carrot") == 2 and _count_storage(k.home, "crop_carrot") == 2 and _count_storage(k.home, "food_flour") == 2, "2.7 Fridge & storage untouched while self+helper suffice")
	_assert(pk_clover.count_item("dish_carrot_potage") == 1 and pk_helper.count_item("dish_carrot_potage") == 0, "2.8 Cooked dish delivered to primary resident only")

	# Cook #2: drains fridge carrot(2->0) BEFORE storage carrot(still 2), and storage flour(2->1)!
	k._on_diy_craft("diy_cook_carrot_potage", 1)
	_assert(_count_fridge(k.home, "crop_carrot") == 0, "2.9 Cook #2 drains fridge before storage", _count_fridge(k.home, "crop_carrot"))
	_assert(_count_storage(k.home, "crop_carrot") == 2, "2.10 Storage carrot preserved until fridge empty", _count_storage(k.home, "crop_carrot"))
	_assert(_count_storage(k.home, "food_flour") == 1, "2.11 Storage flour decremented (2->1)", _count_storage(k.home, "food_flour"))
	_assert(pk_bystander.count_item("crop_carrot") == 10 and pk_bystander.count_item("food_flour") == 10, "2.12 Non-participant culinary items untouched")

	# Freeform procedural cooking pulling rare_cut + harbor_gift ingredients from helper pocket!
	_clear_pockets(pk_clover)
	_clear_pockets(pk_helper)
	k.home.edit_storage().clear()
	k.home.fridge_items.clear()
	pk_helper.add_item("ing_fresh_fish_fillet", 1, -1, "", {"terroir": "lake", "rare_cut": true, "peak_season": true})
	pk_helper.add_item("crop_tomato", 2, -1, "", {"harbor_gift": true, "sell_price_override": 0, "gift_from_fp": "peer_fp_1"})
	k.ui_root.open_diy(true, "freeform_cook", "stove")
	_assert(diy_modal.freeform_mode, "2.13 Freeform cooking composer opens cleanly")
	var free_ids: Array[String] = []
	for fe in diy_modal._cached_free_ingredients:
		free_ids.append(String((fe as Dictionary).get("id", "")))
	_assert(free_ids.has("ing_fresh_fish_fillet") and free_ids.has("crop_tomato"), "2.14 Freeform pantry lists unlocked helper ingredients", free_ids)
	k._on_diy_custom_craft({
		"kind": "freeform_cook",
		"method": "stew",
		"glaze": "cream",
		"seed": 0,
		"ingredients": {"ing_fresh_fish_fillet": 1, "crop_tomato": 2},
		"dish_name": "结伴湖鲜番茄煲",
		"save_recipe": true,
		"bound_cid": "clover",
		"bound_control_seq": k.control_switch_seq,
	})
	_assert(pk_helper.count_item("ing_fresh_fish_fillet") == 0 and pk_helper.count_item("crop_tomato") == 0, "2.15 Freeform cook consumes helper ingredients")
	var dish_slot := {}
	for si in range(pk_clover.slots.size()):
		var sd := pk_clover.get_slot(si)
		if String(sd.get("id", "")) == IsleProceduralCookingScript.CUSTOM_DISH_ITEM_ID:
			dish_slot = sd
			break
	var dish_meta: Dictionary = dish_slot.get("meta", {}) as Dictionary
	_assert(not dish_slot.is_empty(), "2.16 Freeform custom dish delivered to clover's pocket", dish_slot)
	_assert(bool(dish_meta.get("rare_cut", false)) and String(dish_meta.get("terroir", "")) == "lake", "2.17 Helper ingredient provenance inherited onto freeform dish", dish_meta)
	_assert(bool(dish_meta.get("harbor_gift", false)) and int(dish_meta.get("sell_price_override", -1)) == 0, "2.18 Helper 0 G harbor_gift taint propagated (zero laundering)", dish_meta)
	diy_modal.close_modal()

	# Decoupled craft vs cooking preview stock on stove + "_cat_filter = all", AND in-place fridge mutation invalidation!
	_clear_pockets(pk_clover)
	_clear_pockets(pk_helper)
	k.home.edit_storage().clear()
	k.home.fridge_items.clear()
	pk_clover.add_item("wood_normal", 2)
	pk_helper.add_item("wood_normal", 1)
	k.home.edit_storage().append({"id": "wood_normal", "qty": 2, "durability": 0, "variant": "", "meta": {}})
	pk_clover.add_item("crop_carrot", 1)
	pk_helper.add_item("crop_carrot", 1)
	k.home.edit_storage().append({"id": "crop_carrot", "qty": 1, "durability": 0, "variant": "", "meta": {}})
	k.home.edit_storage().append({"id": "food_flour", "qty": 5, "durability": 0, "variant": "", "meta": {}})
	k.home.fridge_items.append({"id": "crop_carrot", "qty": 3, "durability": 0, "variant": "", "meta": {}})
	k.home.fridge_items.append({"id": "wood_normal", "qty": 10, "durability": 0, "variant": "", "meta": {}})

	k.ui_root.open_diy(true, "all", "stove")
	_assert(diy_modal.station_mode == "stove" and diy_modal._cat_filter == "all" and not diy_modal.freeform_mode, "2.19 Stove modal opened in 'all' category cleanly", [diy_modal.station_mode, diy_modal._cat_filter, diy_modal.freeform_mode])
	_assert(diy_modal.get_preview_unlocked_count("wood_normal", false) == 5, "2.20 Craft preview on stove/'all' counts self(2)+helper(1)+storage(2)=5 and excludes fridge(10)", diy_modal.get_preview_unlocked_count("wood_normal", false))
	_assert(diy_modal.get_preview_unlocked_count("wood_normal", true) == 15, "2.21 Cooking preview includes fridge wood(10) -> 15", diy_modal.get_preview_unlocked_count("wood_normal", true))
	_assert(diy_modal.get_preview_unlocked_count("crop_carrot", false) == 3, "2.22 Craft preview for crop_carrot excludes fridge(3) -> 3", diy_modal.get_preview_unlocked_count("crop_carrot", false))
	_assert(diy_modal.get_preview_unlocked_count("crop_carrot", true) == 6 and diy_modal.get_preview_unlocked_count("crop_carrot") == 6, "2.23 Cooking preview & default stove preview include fridge(3) -> 6", [diy_modal.get_preview_unlocked_count("crop_carrot", true), diy_modal.get_preview_unlocked_count("crop_carrot")])
	var chk_craft_no_fr := k.diy.can_craft_on("diy_wooden_chair", pk_clover, "craft", 1, {}, {}, k.home, pk_helper)
	_assert(not bool(chk_craft_no_fr.get("ok", false)) and String(chk_craft_no_fr.get("reason", "")) == "insufficient_materials", "2.24 Craft can_craft_on matches craft preview (5 < 6, excludes fridge)", chk_craft_no_fr)
	var chk_cook_with_fr := k.diy.can_craft_on("diy_cook_carrot_potage", pk_clover, "cooking", 3, {}, {}, k.home, pk_helper)
	_assert(bool(chk_cook_with_fr.get("ok", false)) and diy_modal.get_max_craftable("diy_cook_carrot_potage") == 3, "2.25 Cooking can_craft_on & max_craftable match cooking preview (6/2=3)", [chk_cook_with_fr, diy_modal.get_max_craftable("diy_cook_carrot_potage")])

	# In-place mutation of k.home.fridge_items[0]["qty"] (same array length!) must invalidate cache immediately
	var fr_len_before := k.home.fridge_items.size()
	k.home.fridge_items[0]["qty"] = 1
	_assert(k.home.fridge_items.size() == fr_len_before, "2.26 In-place fridge qty edit keeps fridge_items.size() unchanged")
	_assert(diy_modal.get_preview_unlocked_count("crop_carrot", true) == 4 and diy_modal.get_max_craftable("diy_cook_carrot_potage") == 2, "2.27 In-place fridge qty edit immediately refreshes cooking preview (6->4) and max_craftable (3->2)", [diy_modal.get_preview_unlocked_count("crop_carrot", true), diy_modal.get_max_craftable("diy_cook_carrot_potage")])
	_assert(diy_modal.get_preview_unlocked_count("crop_carrot", false) == 3, "2.28 Craft preview remains unaffected at 3 after fridge qty edit", diy_modal.get_preview_unlocked_count("crop_carrot", false))
	# In-place lock toggle on fridge slot (same array length & qty!) must also invalidate cache immediately
	k.home.fridge_items[0]["locked"] = true
	_assert(diy_modal.get_preview_unlocked_count("crop_carrot", true) == 3 and diy_modal.get_max_craftable("diy_cook_carrot_potage") == 1, "2.29 In-place fridge lock toggle immediately refreshes cooking preview (4->3) and max_craftable (2->1)", [diy_modal.get_preview_unlocked_count("crop_carrot", true), diy_modal.get_max_craftable("diy_cook_carrot_potage")])
	diy_modal.close_modal()

	# Exit back outdoors near workbench/stove
	k.exit_interior()
	await process_frame
	_place_actor_near_world(k, "clover", wb_world + Vector3(0.0, 0.0, 1.0))

	# ==========================================================================
	# 3. Strict Protection Guards (Locked / Personal / Gift / Tools / Money)
	# ==========================================================================
	_clear_pockets(pk_clover)
	_clear_pockets(pk_helper)
	k.home.edit_storage().clear()
	k.home.fridge_items.clear()

	var wl_helper := k.get_resident_wallet("starter_uchi")
	wl_helper.pocket_bells = 5000
	wl_helper.abd_bells = 20000

	pk_helper.add_item("wood_normal", 6, -1, "", {"locked": true})
	pk_helper.add_item("wood_normal", 6, -1, "", {"protected": true})
	pk_helper.add_item("wood_normal", 6, -1, "", {"keepsake": true})
	pk_helper.add_item("wood_normal", 6, -1, "", {"personal_owner": "starter_uchi"})
	pk_helper.add_item("wood_normal", 6, -1, "", {"owner_cid": "starter_uchi"})
	pk_helper.add_item("wood_normal", 6, -1, "", {"gift_to": "starter_uchi"})
	pk_helper.add_item("wood_normal", 6, -1, "", {"gift_from": "clover"})
	pk_helper.add_item("bells_bag_1000", 1)
	pk_helper.add_item("nook_miles_ticket", 1)
	pk_helper.add_item("wetsuit_stripe", 1)
	pk_helper.add_item("tool_flimsy_axe", 1) # unlocked, UNEQUIPPED tool -> MUST STILL BE BLOCKED!
	var rod_add: Dictionary = pk_helper.add_item("tool_flimsy_rod", 1)
	var rod_slot: int = int((rod_add.get("touched_slots", [-1]) as Array)[0])
	pk_helper.equip_slot(rod_slot)

	k.ui_root.open_diy(true, "all", "workbench")
	_assert(diy_modal.get_preview_unlocked_count("wood_normal") == 0, "3.1 All 7 locked/protected/keepsake/personal/gift helper wood stacks are invisible", diy_modal.get_preview_unlocked_count("wood_normal"))
	_assert(diy_modal.get_preview_unlocked_count("tool_flimsy_axe") == 0, "3.2 Helper unequipped tool_flimsy_axe is invisible", diy_modal.get_preview_unlocked_count("tool_flimsy_axe"))
	_assert(diy_modal.get_max_craftable("diy_wooden_chair") == 0, "3.3 Cannot craft chair using helper protected wood", diy_modal.get_max_craftable("diy_wooden_chair"))
	var chk_prot := k.diy.can_craft_on("diy_wooden_chair", pk_clover, "craft", 1, {}, {}, k.home, pk_helper)
	_assert(not bool(chk_prot.get("ok", false)) and String(chk_prot.get("reason", "")) == "insufficient_materials", "3.4 Engine rejects protected helper wood as insufficient_materials (no false lock toast)", chk_prot)

	# Add unlocked wood_normal x3 to helper; diy_stone_axe requires tool_flimsy_axe:1 + wood_normal:3
	pk_helper.add_item("wood_normal", 3)
	_assert(diy_modal.get_preview_unlocked_count("wood_normal") == 3, "3.5 Only the unlocked 3 helper wood is previewed", diy_modal.get_preview_unlocked_count("wood_normal"))
	# Verify self-locked + helper-unlocked triggers materials_locked properly (never false-positive on helper locks!)
	pk_clover.add_item("wood_normal", 3, -1, "", {"locked": true})
	var chk_self_lock := k.diy.can_craft_on("diy_wooden_chair", pk_clover, "craft", 1, {}, {}, k.home, pk_helper)
	_assert(not bool(chk_self_lock.get("ok", false)) and String(chk_self_lock.get("reason", "")) == "materials_locked", "3.5b Self locked(3) + helper unlocked(3) triggers materials_locked for cost 6", chk_self_lock)
	_clear_pockets(pk_clover)
	# Verify harbor_gift taint follows exact consumption order (self normal first -> untainted; spill to helper gift -> tainted!)
	var pk_tmp_self := IslePocketsScript.new()
	pk_tmp_self.setup(db, 20)
	var pk_tmp_help := IslePocketsScript.new()
	pk_tmp_help.setup(db, 20)
	pk_tmp_self.add_item("wood_normal", 6)
	pk_tmp_help.add_item("wood_normal", 6, -1, "", {"harbor_gift": true, "sell_price_override": 0})
	var r_untainted := k.diy.craft_on("diy_wooden_chair", pk_tmp_self, "craft", null, 1, {}, {}, null, pk_tmp_help)
	var untainted_slot := pk_tmp_self.get_slot(0)
	_assert(bool(r_untainted.get("ok", false)) and not IslePocketsScript.is_harbor_gift_slot(untainted_slot), "3.5c Self-only normal stock produces untainted chair even when helper holds harbor_gift wood", untainted_slot)
	_clear_pockets(pk_tmp_self)
	pk_tmp_self.add_item("wood_normal", 4)
	var r_tainted := k.diy.craft_on("diy_wooden_chair", pk_tmp_self, "craft", null, 1, {}, {}, null, pk_tmp_help)
	var tainted_slot := pk_tmp_self.get_slot(0)
	_assert(bool(r_tainted.get("ok", false)) and IslePocketsScript.is_harbor_gift_slot(tainted_slot), "3.5d Spilling 2 units into helper's harbor_gift wood taints crafted chair as 0G harbor_gift", tainted_slot)
	_assert(diy_modal.get_max_craftable("diy_stone_axe") == 0, "3.6 Helper's tool_flimsy_axe cannot fulfill diy_stone_axe", diy_modal.get_max_craftable("diy_stone_axe"))
	# Now give clover her own tool_flimsy_axe -> uses clover's axe + helper's unlocked 3 wood!
	pk_clover.add_item("tool_flimsy_axe", 1)
	_assert(diy_modal.get_max_craftable("diy_stone_axe") == 1, "3.7 With clover's own axe + helper's unlocked wood, diy_stone_axe max=1", diy_modal.get_max_craftable("diy_stone_axe"))
	k._on_diy_craft("diy_stone_axe", 1)
	_assert(pk_clover.count_item("tool_stone_axe") == 1 and pk_clover.count_item("tool_flimsy_axe") == 0, "3.8 Clover's axe upgraded to stone axe")
	_assert(pk_helper.count_item("tool_flimsy_axe") == 1 and pk_helper.count_item("tool_flimsy_rod") == 1 and pk_helper.equipped_slot == rod_slot, "3.9 Helper's tools & equipped slot remain 100% untouched")
	_assert(pk_helper.count_item("wood_normal") == 42, "3.10 Helper's 7x6=42 protected wood stacks remain 100% untouched (only unlocked 3 consumed)", pk_helper.count_item("wood_normal"))
	_assert(pk_helper.count_item("bells_bag_1000") == 1 and pk_helper.count_item("nook_miles_ticket") == 1 and pk_helper.count_item("wetsuit_stripe") == 1, "3.11 Helper's bells bag, ticket, and clothing untouched")
	_assert(wl_helper.pocket_bells == 5000 and wl_helper.abd_bells == 20000, "3.12 Helper's wallet bells untouched")
	diy_modal.close_modal()

	# ==========================================================================
	# 4A. Full-Pocket Consistency when Controlled Resident has home == null
	#     (Partner controlled, Clover helper — NEVER touches Clover's home or pockets for output!)
	# ==========================================================================
	var tk_p: Dictionary = k.take_player_control("starter_uchi")
	_assert(bool(tk_p.get("ok", false)) and k.controlled_cid == "starter_uchi", "4.1 Switched control to starter_uchi", tk_p)
	_assert(k.resident_helper_cid() == "clover", "4.2 Direct switch to paired helper seamlessly hands over leader (clover becomes helper)", k.resident_helper_cid())
	_place_actor_near_world(k, "starter_uchi", wb_world + Vector3(0.0, 0.0, 1.0))
	var help_cl: Dictionary = k.request_resident_help("clover")
	_assert(bool(help_cl.get("ok", false)) and k.resident_helper_cid() == "clover", "4.3 Paired starter_uchi (leader) with clover (helper)", help_cl)
	_assert(k.get_resident_home("starter_uchi") == null, "4.4 Partner has home == null (partner_cabin has no IsleHome storage)")

	_clear_pockets(pk_helper) # starter_uchi (now controlled!)
	_clear_pockets(pk_clover) # clover (now helper!)
	k.home.edit_storage().clear()
	k.home.edit_storage().append({"id": "wood_normal", "qty": 20, "durability": 0, "variant": "", "meta": {}})
	pk_clover.add_item("wood_normal", 12)
	# Fill all 20 slots of starter_uchi's pockets with stone x1 (0 free slots, 0 wood)
	for si in range(pk_helper.capacity):
		pk_helper.edit_slots()[si] = {"id": "stone", "qty": 1, "durability": 0, "variant": "", "meta": {}}

	k.ui_root.open_diy(true, "housewares", "workbench")
	_assert(diy_modal.get_preview_unlocked_count("wood_normal") == 12, "4.5 Preview counts ONLY clover helper pocket(12), NOT clover's home_clover storage(20)", diy_modal.get_preview_unlocked_count("wood_normal"))
	_assert(diy_modal.get_max_craftable("diy_wooden_chair") == 0, "4.6 Full pocket with 0 freed self slots reports max_craftable=0", diy_modal.get_max_craftable("diy_wooden_chair"))
	var chk_pf := k.diy.can_craft_on("diy_wooden_chair", pk_helper, "craft", 1, {}, {}, null, pk_clover)
	_assert(not bool(chk_pf.get("ok", false)) and String(chk_pf.get("reason", "")) == "pocket_full", "4.7 Engine returns exact pocket_full when home==null and self pocket has no room", chk_pf)
	k._on_diy_craft("diy_wooden_chair", 1)
	_assert(pk_clover.count_item("wood_normal") == 12 and pk_clover.count_item("furn_wooden_chair") == 0 and pk_helper.count_item("furn_wooden_chair") == 0, "4.8 Failed full-pocket craft deducts 0 materials and creates 0 items")
	_assert(_count_storage(k.home, "wood_normal") == 20, "4.9 Helper's home_clover storage completely untouched")

	# Replace slot 19 of starter_uchi with wood_normal x2 (still 20/20 full!):
	# Crafting 1 chair frees slot 19 (2 self + 4 helper) -> fits 1 chair, NOT 2!
	pk_helper.edit_slots()[19] = {"id": "wood_normal", "qty": 2, "durability": 0, "variant": "", "meta": {}}
	_assert(diy_modal.get_preview_unlocked_count("wood_normal") == 14, "4.10 Preview updates to self(2)+helper(12)=14", diy_modal.get_preview_unlocked_count("wood_normal"))
	_assert(diy_modal.get_max_craftable("diy_wooden_chair") == 1, "4.11 Tight full pocket allows exactly 1 chair (not 2)", diy_modal.get_max_craftable("diy_wooden_chair"))
	k._on_diy_craft("diy_wooden_chair", 1)
	_assert(pk_helper.count_item("furn_wooden_chair") == 1 and pk_clover.count_item("furn_wooden_chair") == 0, "4.12 Chair placed into starter_uchi's freed slot (output belongs to controlled resident)")
	_assert(pk_helper.count_item("wood_normal") == 0 and pk_clover.count_item("wood_normal") == 8, "4.13 Self(2->0) + Helper(12->8) exact deduction")
	_assert(_count_storage(k.home, "wood_normal") == 20, "4.14 Helper's home storage still untouched")

	# Stackable merge into 20/20 full pocket: normal clam stacks onto fish_bait, 0G harbor_gift clam rejects pocket_full!
	pk_helper.edit_slots()[18] = {"id": "fish_bait", "qty": 5, "durability": 0, "variant": "", "meta": {}}
	_clear_pockets(pk_clover)
	pk_clover.add_item("manila_clam", 1, -1, "", {"harbor_gift": true, "sell_price_override": 0})
	var chk_hg_full := k.diy.can_craft_on("diy_fish_bait", pk_helper, "craft", 1, {}, {}, null, pk_clover)
	_assert(not bool(chk_hg_full.get("ok", false)) and String(chk_hg_full.get("reason", "")) == "pocket_full", "4.15 0G harbor_gift helper ingredient cannot merge onto non-gift stack in full pocket", chk_hg_full)
	_clear_pockets(pk_clover)
	pk_clover.add_item("manila_clam", 1)
	var chk_norm_full := k.diy.can_craft_on("diy_fish_bait", pk_helper, "craft", 1, {}, {}, null, pk_clover)
	_assert(bool(chk_norm_full.get("ok", false)), "4.16 Normal helper ingredient merges stackable fish_bait into full pocket", chk_norm_full)
	k._on_diy_craft("diy_fish_bait", 1)
	_assert(pk_helper.count_item("fish_bait") == 6 and pk_clover.count_item("manila_clam") == 0, "4.17 Stacked fish_bait increased 5->6 on controlled resident")
	diy_modal.close_modal()

	# ==========================================================================
	# 4B. Full-Pocket Overflow to Controlled Resident's Own Home (home != null)
	# ==========================================================================
	k.take_player_control("clover")
	_place_actor_near_world(k, "clover", stove_world + Vector3(0.0, 0.0, 1.0))
	k.request_resident_help("starter_uchi")
	_clear_pockets(pk_clover)
	_clear_pockets(pk_helper)
	k.home.edit_storage().clear()
	k.home.fridge_items.clear()
	for si2 in range(pk_clover.capacity):
		pk_clover.edit_slots()[si2] = {"id": "stone", "qty": 1, "durability": 0, "variant": "", "meta": {}}
	pk_helper.add_item("wood_normal", 6)
	pk_helper.add_item("crop_carrot", 2)
	pk_helper.add_item("food_flour", 1)
	# Move near plaza workbench for chair craft
	_place_actor_near_world(k, "clover", wb_world + Vector3(0.0, 0.0, 1.0))
	k.ui_root.open_diy(true, "housewares", "workbench")
	_assert(diy_modal.get_max_craftable("diy_wooden_chair") == 1, "4.18 With home!=null, full-pocket DIY overflows cleanly (max=1)", diy_modal.get_max_craftable("diy_wooden_chair"))
	k._on_diy_craft("diy_wooden_chair", 1)
	_assert(pk_helper.count_item("wood_normal") == 0 and _count_storage(k.home, "furn_wooden_chair") == 1 and pk_helper.count_item("furn_wooden_chair") == 0, "4.19 Full-pocket DIY delivers chair to clover's home storage, never helper")
	diy_modal.close_modal()

	_place_actor_near_world(k, "clover", stove_world + Vector3(0.0, 0.0, 1.0))
	k.ui_root.open_diy(true, "cooking_book", "stove")
	k._on_diy_craft("diy_cook_carrot_potage", 1)
	_assert(pk_helper.count_item("crop_carrot") == 0 and pk_helper.count_item("food_flour") == 0, "4.20 Full-pocket stove consumes helper ingredients")
	_assert(_count_fridge(k.home, "dish_carrot_potage") == 1 and pk_helper.count_item("dish_carrot_potage") == 0, "4.21 Full-pocket dish delivers to clover's home fridge, never helper")
	diy_modal.close_modal()

	# ==========================================================================
	# 5. Atomic Disk-Fault Transaction Rollback (DIY & Freeform Cooking)
	# ==========================================================================
	_place_actor_near_world(k, "clover", wb_world + Vector3(0.0, 0.0, 1.0))
	_clear_pockets(pk_clover)
	_clear_pockets(pk_helper)
	k.home.edit_storage().clear()
	k.home.fridge_items.clear()
	pk_clover.add_item("wood_normal", 2)
	pk_helper.add_item("wood_normal", 4)
	k.home.edit_storage().append({"id": "wood_normal", "qty": 6, "durability": 0, "variant": "", "meta": {}})
	var crafted_before := k.diy.crafted_count
	var clover_snap := pk_clover.to_dict()
	var helper_snap := pk_helper.to_dict()
	var storage_snap := k.home.storage_items.duplicate(true)

	k.ui_root.open_diy(true, "housewares", "workbench")
	k.save_store._test_fail_before_rename = true
	k._on_diy_craft("diy_wooden_chair", 2) # Would touch self(2), helper(4), storage(6)
	k.save_store._test_fail_before_rename = false

	_assert(pk_clover.to_dict() == clover_snap, "5.1 Disk-fault rollback restores clover pockets 1:1")
	_assert(pk_helper.to_dict() == helper_snap, "5.2 Disk-fault rollback restores helper pockets 1:1")
	_assert(k.home.storage_items == storage_snap, "5.3 Disk-fault rollback restores home storage 1:1")
	_assert(k.diy.crafted_count == crafted_before, "5.4 Disk-fault rollback restores diy.crafted_count")
	diy_modal.close_modal()

	# Same disk-fault rollback for freeform cooking with save_recipe=true!
	_place_actor_near_world(k, "clover", stove_world + Vector3(0.0, 0.0, 1.0))
	_clear_pockets(pk_clover)
	_clear_pockets(pk_helper)
	pk_clover.add_item("crop_carrot", 1)
	pk_helper.add_item("crop_tomato", 1)
	var rec_cnt_before := k.diy.custom_recipes.size()
	var cook_cnt_before := k.diy.cooked_count
	k.save_store._test_fail_before_rename = true
	k._on_diy_custom_craft({
		"kind": "freeform_cook",
		"method": "stew",
		"glaze": "terra",
		"seed": 2,
		"ingredients": {"crop_carrot": 1, "crop_tomato": 1},
		"dish_name": "回滚测试汤",
		"save_recipe": true,
		"bound_cid": "clover",
		"bound_control_seq": k.control_switch_seq,
	})
	k.save_store._test_fail_before_rename = false
	_assert(pk_clover.count_item("crop_carrot") == 1 and pk_helper.count_item("crop_tomato") == 1, "5.5 Freeform disk-fault rollback restores both self and helper ingredients")
	_assert(k.diy.custom_recipes.size() == rec_cnt_before and k.diy.cooked_count == cook_cnt_before, "5.6 Freeform disk-fault rollback restores custom_recipes and cooked_count")

	# ==========================================================================
	# 6. Woodcraft Studio Local Workbench Consistency (Self -> Helper, No Locked)
	# ==========================================================================
	_place_actor_near_world(k, "clover", wb_world + Vector3(0.0, 0.0, 1.0))
	_clear_pockets(pk_clover)
	_clear_pockets(pk_helper)
	var bp := IsleCustomWoodcraftScript.make_starter_blueprint("chair_ergo")
	var cat_wc := ValleyCatalog.new()
	cat_wc.load_all()
	var wc_pl: Dictionary = IsleCustomWoodcraftScript.compile_voxel_studio(
		cat_wc, bp["grid"] as PackedInt32Array, int(bp["dim"]), String(bp["mount_mode"]), "结伴木椅", "麦麦", "", db
	)
	_assert(bool(wc_pl.get("ok", false)), "6.1 Woodcraft blueprint compiles cleanly", wc_pl.get("reason", ""))
	var wc_cost: Dictionary = wc_pl.get("cost", {}) as Dictionary
	_assert(not wc_cost.is_empty(), "6.2 Woodcraft blueprint has non-empty material cost", wc_cost)
	# Split cost: 1 unit of first mat in clover, rest in helper + locked decoy stack in helper
	var first_mat := String(wc_cost.keys()[0])
	for mk_v in wc_cost.keys():
		var mk := String(mk_v)
		var q_need := int(wc_cost[mk])
		if mk == first_mat and q_need > 1:
			pk_clover.add_item(mk, 1)
			pk_helper.add_item(mk, q_need - 1)
		else:
			pk_helper.add_item(mk, q_need)
		pk_helper.add_item(mk, 5, -1, "", {"locked": true})
	_assert(IsleCustomWoodcraftScript.count_custom_material(first_mat, pk_clover, db, pk_helper) == int(wc_cost[first_mat]), "6.3 Woodcraft count_custom_material counts self+unlocked helper only", IsleCustomWoodcraftScript.count_custom_material(first_mat, pk_clover, db, pk_helper))
	# Full clover pockets when clover only holds 0 of cost (and helper holds full cost) -> must reject pocket_full!
	var pk_full_test := IslePocketsScript.new()
	pk_full_test.setup(db, 20)
	for fi in range(20):
		pk_full_test.edit_slots()[fi] = {"id": "stone", "qty": 1, "durability": 0, "variant": "", "meta": {}}
	var pk_help_full := IslePocketsScript.new()
	pk_help_full.setup(db, 20)
	for mk_f in wc_cost.keys():
		pk_help_full.add_item(String(mk_f), int(wc_cost[mk_f]))
	var wc_full_chk := IsleCustomWoodcraftScript.can_craft_custom(wc_pl, pk_full_test, k.ugc_registry, true, "workbench", pk_help_full, db)
	_assert(not bool(wc_full_chk.get("ok", false)) and String(wc_full_chk.get("reason", "")) == "pocket_full", "6.4 Woodcraft full-pocket check uses primary pocket portion only", wc_full_chk)
	# Actual local woodcraft craft via kernel:
	k.ugc_registry.catalog = cat_wc
	k._on_diy_custom_craft(wc_pl)
	var wc_iid := String(wc_pl.get("item_id", ""))
	_assert(pk_clover.count_item(wc_iid) == 1 and pk_helper.count_item(wc_iid) == 0, "6.5 Woodcraft output delivered to clover's pockets only")
	for mk_v2 in wc_cost.keys():
		var mk2 := String(mk_v2)
		_assert(pk_helper.count_item(mk2) == 5, "6.6 Woodcraft consumed unlocked helper stock and preserved locked stack(5)", [mk2, pk_helper.count_item(mk2)])

	# ==========================================================================
	# 7. Strictly Player Local Workbench Only (NOT Agent / NOT Autonomy) & Team End
	# ==========================================================================
	_place_actor_near_world(k, "clover", wb_world + Vector3(0.0, 0.0, 1.0))
	_clear_pockets(pk_clover)
	_clear_pockets(pk_helper)
	k.home.edit_storage().clear()
	k.home.fridge_items.clear()
	pk_clover.add_item("wood_normal", 2)
	pk_helper.add_item("wood_normal", 10)
	pk_helper.add_item("crop_carrot", 4)
	_assert(k.resident_helper_cid() == "starter_uchi", "7.1 Temporary helper is actively paired before Agent probe")

	# Agent Gateway craft_diy MUST NOT see helper pockets!
	# 1) While player controls clover with helper paired: clover Agent craft is blocked by player_priority_active,
	#    and bystander Agent craft (no player hold) beside workbench returns insufficient_materials (never sees helper!).
	var gw = k.resident_gateway
	var ag_diy_pri: Dictionary = gw._exec_craft_diy("clover", {
		"recipe_id": "diy_wooden_chair",
		"qty": 1,
		"use_home_storage": false,
	})
	_assert(not bool(ag_diy_pri.get("ok", false)), "7.2a Agent Gateway craft_diy on player-controlled clover is blocked while paired", ag_diy_pri)
	_clear_pockets(pk_bystander)
	pk_bystander.add_item("wood_normal", 2)
	_place_actor_near_world(k, bystander_cid, wb_world + Vector3(0.0, 0.0, 1.0))
	var ag_bystander_diy: Dictionary = gw._exec_craft_diy(bystander_cid, {
		"recipe_id": "diy_wooden_chair",
		"qty": 1,
		"use_home_storage": false,
	})
	_assert(not bool(ag_bystander_diy.get("ok", false)) and String(ag_bystander_diy.get("reason", "")) == "insufficient_materials", "7.2b Agent Gateway craft_diy on unheld resident cannot access helper pockets", ag_bystander_diy)
	# 2) Even if Agent directly invokes IsleDiy with default args (the exact Gateway path) while team is active, helper is never consulted!
	var ag_default_diy := k.diy.craft_on("diy_wooden_chair", pk_clover, "craft", null, 1, {}, {}, null)
	_assert(not bool(ag_default_diy.get("ok", false)) and String(ag_default_diy.get("reason", "")) == "insufficient_materials", "7.2c Default IsleDiy.craft_on (Agent/autonomy signature) never pulls helper stock", ag_default_diy)
	_assert(pk_helper.count_item("wood_normal") == 10 and pk_clover.count_item("wood_normal") == 2, "7.3 Helper & clover pockets untouched after rejected Agent craft")

	# 3) Release player hold on clover so Agent CAN invoke _exec_craft_diy("clover", ...) directly -> team auto-ends & Agent gets insufficient_materials!
	k.release_player_control_of("clover")
	_assert(k.resident_helper_cid() == "", "7.3b Releasing player control automatically clears temporary team", k.resident_helper_cid())
	var ag_clover_diy: Dictionary = gw._exec_craft_diy("clover", {
		"recipe_id": "diy_wooden_chair",
		"qty": 1,
		"use_home_storage": false,
	})
	_assert(not bool(ag_clover_diy.get("ok", false)) and String(ag_clover_diy.get("reason", "")) == "insufficient_materials", "7.3c Agent Gateway craft_diy on clover cannot pull starter_uchi pockets", ag_clover_diy)
	_place_actor_near_world(k, "clover", stove_world + Vector3(0.0, 0.0, 1.0))
	var ag_cook: Dictionary = gw._exec_craft_diy("clover", {
		"method": "stew",
		"glaze": "cream",
		"seed": 0,
		"ingredients": {"crop_carrot": 2},
		"use_home_storage": true,
	})
	_assert(not bool(ag_cook.get("ok", false)) and String(ag_cook.get("reason", "")) == "insufficient_materials", "7.4 Agent Gateway freeform cooking cannot use helper pockets", ag_cook)
	_assert(pk_helper.count_item("crop_carrot") == 4, "7.5 Helper culinary stock untouched by Agent")
	# Re-take control & re-pair team for autonomy and end_resident_help checks:
	k.take_player_control("clover")
	k.request_resident_help("starter_uchi")
	_assert(k.resident_helper_cid() == "starter_uchi", "7.5b Re-paired helper for autonomy and team-end checks")

	# Offline autonomy (IsleHousekeeping) MUST NOT see helper pockets!
	var hk_pick: String = IsleHousekeepingScript.recipe(k)
	_assert(hk_pick.is_empty(), "7.6 Offline autonomy IsleHousekeeping ignores helper ingredients", hk_pick)

	# Local UI preview while paired vs immediately after end_resident_help():
	_place_actor_near_world(k, "clover", wb_world + Vector3(0.0, 0.0, 1.0))
	k.ui_root.open_diy(true, "housewares", "workbench")
	_assert(diy_modal.get_preview_unlocked_count("wood_normal") == 12 and diy_modal.get_max_craftable("diy_wooden_chair") == 2, "7.7 Local workbench modal sees self(2)+helper(10)=12 while paired")
	k.end_resident_help()
	_assert(k.resident_helper_cid() == "", "7.8 end_resident_help() clears helper")
	_assert(diy_modal.get_preview_unlocked_count("wood_normal") == 2 and diy_modal.get_max_craftable("diy_wooden_chair") == 0, "7.9 Ending team immediately drops preview(12->2) and max_craftable(2->0)")
	k._on_diy_craft("diy_wooden_chair", 1)
	_assert(pk_helper.count_item("wood_normal") == 10 and pk_clover.count_item("furn_wooden_chair") == 0, "7.10 After end_resident_help(), local craft cannot pull former helper's materials")

	# Ephemeral scene (away from main island) guard:
	k.request_resident_help("starter_uchi")
	_assert(k.get_craft_helper_pockets("clover") == pk_helper, "7.11 Re-paired helper resolves on main island")
	k.session.is_ephemeral_scene = true
	_assert(k.get_craft_helper_pockets("clover") == null, "7.12 Ephemeral/guest scene blocks helper pocket access")
	k.session.is_ephemeral_scene = false

	# ==========================================================================
	# 8. Dual/Compact Resolution Layout Sanity (`1320x828`, `540x360`, `440x276`)
	# ==========================================================================
	for vp_sz in [Vector2(1320, 828), Vector2(540, 360), Vector2(440, 276)]:
		diy_modal.size = vp_sz
		diy_modal._compute_layout()
		var pr: Rect2 = diy_modal.get_panel_rect()
		_assert(pr.has_area() and pr.size.x <= vp_sz.x and pr.size.y <= vp_sz.y, "8.1 DIY modal fits inside %s with helper active" % str(vp_sz), pr)
	diy_modal.close_modal()

	# Clean shutdown & temp directory removal
	k.shutdown_kernel()
	root.remove_child(k)
	k.free()
	await process_frame
	_cleanup_dir(ProjectSettings.globalize_path(tmp_root))

	if _fail > 0:
		printerr("ISLE_TEAM_MATERIALS_CHECK_FAIL pass=%d fail=%d" % [_pass, _fail])
		for f_msg in _failures:
			printerr("  -> %s" % f_msg)
		quit(1)
		return
	print("ISLE_TEAM_MATERIALS_CHECK_PASS pass=%d fail=0" % _pass)
	quit(0)


func _cleanup_dir(abs_path: String) -> void:
	if not DirAccess.dir_exists_absolute(abs_path):
		return
	var d := DirAccess.open(abs_path)
	if d == null:
		return
	d.list_dir_begin()
	var fn := d.get_next()
	while not fn.is_empty():
		if fn != "." and fn != "..":
			var p := abs_path.path_join(fn)
			if d.current_is_dir():
				_cleanup_dir(p)
			else:
				DirAccess.remove_absolute(p)
		fn = d.get_next()
	d.list_dir_end()
	DirAccess.remove_absolute(abs_path)
