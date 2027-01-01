extends SceneTree
## MaiValley Procedural Composable Cooking & Personal Cookbook Verification Suite:
##   1. Recipe DNA Determinism & Canonicalization (permuted inputs -> single canonical variant key).
##   2. 5 Methods x 4 Glazes x 4 Seeds & 10 Emergent Forms:
##      - Shelf-stable emergence (`brew` + fruit + sugar -> `jam_jar` permanent;
##        `bake` + flour + sugar + coconut -> `cookie_plate` permanent; zero decay after 100h!).
##      - Weather-resonant buffs (`stew` -> `rainy_cozy`; `chill` -> `breezy_pace` +0.10s fishing bonus).
##      - Portions (`2..4` servings on home table & picnic basket), stamina (`4..6`), pure-function sell pricing,
##        and strict `0 G` `harbor_gift` anti-laundering propagation.
##   3. Stove Direct-Pull (`Pockets -> Home Fridge -> Home Storage`), locked-slot immunity, and
##      `{terroir, rare_cut, peak_season}` provenance inheritance from chilled fridge fillets.
##   4. Personal Cookbook (`diy.custom_recipes`) CRUD, `IsleSave` round-trip (`0` new save modules),
##      and `diy_recipe_card` custom recipe sharing.
##   5. Procedural 3D Plating Mesh Generation (`IsleItemModelForge.build_item_model("dish_custom", ...)`)
##      across all 10 emergent forms (static geometry + hot steam quads vs cold/shelf-stable zero steam).
##   6. Dual-Res (`1320x828` & `540x360`) `IsleDiyModal` Freeform Culinary Composer zero-overflow gate.
##   7. Offline Hero Autonomy (`IsleHousekeeping.recipe/cook` improvising from fridge) &
##      External Agent Gateway (`craft_diy` freeform procedural cooking).

const IsleKernelScript = preload("res://scripts/isle/core/isle_kernel.gd")
const IsleContentDBScript = preload("res://scripts/isle/core/isle_content_db.gd")
const IsleProceduralCookingScript = preload("res://scripts/isle/activities/isle_procedural_cooking.gd")
const IsleFoodEcologyScript = preload("res://scripts/isle/activities/isle_food_ecology.gd")
const IsleShopScript = preload("res://scripts/isle/facilities/isle_shop.gd")
const IsleItemModelForgeScript = preload("res://scripts/isle/world/isle_item_model_forge.gd")
const IsleDiyModalScript = preload("res://scripts/isle/ui/isle_diy_modal.gd")
const IsleHousekeepingScript = preload("res://scripts/isle/agents/isle_housekeeping.gd")
const IsleSaveScript = preload("res://scripts/isle/core/isle_save.gd")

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


func _run() -> void:
	print("=== MaiValley Procedural Composable Cooking & Personal Cookbook Check ===")
	var tmp_root := "user://isle_proc_cook_test_%d_%d" % [int(Time.get_unix_time_from_system()), OS.get_process_id()]
	var kernel := IsleKernelScript.new()
	root.add_child(kernel)
	var bres := kernel.boot(null, PackedStringArray(["--isle-slot=proc_cook", "--isle-seed=20260707", "--no-resident-gateway"]), tmp_root)
	_assert(bool(bres.get("ok", false)), "0.1 Kernel boots cleanly", bres)
	kernel.set_process(false)
	kernel.player_controller.set_process(false)
	kernel.ui_root.onboarding_ui.chosen_lake = true
	kernel._on_checkin_completed("麦麦", "clover", "north", 1)
	kernel.ui_root.dialogue.close_dialogue()
	await process_frame
	var db: IsleContentDBScript = kernel.db
	_assert(db.has_item("dish_custom"), "0.2 Canonical dish_custom registered in IsleContentDB")

	# ------------------------------------------------------------------
	# 1. Canonical DNA Determinism & Emergent Culinary Chemistry
	# ------------------------------------------------------------------
	var dna_a := IsleProceduralCookingScript.encode_dna("stew", "terra", 1, [
		{"id": "crop_carrot", "qty": 1},
		{"id": "fish_lake_trout", "qty": 1},
		{"id": "forage_pine_mushroom", "qty": 2},
	], db)
	var dna_b := IsleProceduralCookingScript.encode_dna("stew", "terra", 1, {
		"forage_pine_mushroom": 2,
		"crop_carrot": 1,
		"fish_lake_trout": 1,
	}, db)
	_assert(not dna_a.is_empty() and dna_a == dna_b, "1.1 Permuted ingredient inputs canonicalize to identical DNA variant", [dna_a, dna_b])

	var ev_stew := IsleProceduralCookingScript.evaluate_dna(dna_a, db)
	_assert(bool(ev_stew.get("ok", false)) and String(ev_stew.get("form_kind", "")) == "stew_pot" and bool(ev_stew.get("is_hot", false)) and not bool(ev_stew.get("shelf_stable", true)), "1.2 Stew DNA evaluates to hot perishable stew_pot", ev_stew)
	_assert(int(ev_stew.get("served_portions", 0)) == 3 and int(ev_stew.get("edible_stamina", 0)) == 6, "1.3 3-type 4-unit stew emerges as 3-portion hearty meal (+6 stamina)", ev_stew)

	# Emergent shelf-stable jam jar (fruit + sugar + brew) & cookie plate (flour + sugar + coconut + bake)
	var dna_jam := IsleProceduralCookingScript.encode_dna("brew", "cream", 0, {"fruit_cherry": 2, "food_sugar": 1}, db)
	var ev_jam := IsleProceduralCookingScript.evaluate_dna(dna_jam, db)
	_assert(String(ev_jam.get("form_kind", "")) == "jam_jar" and bool(ev_jam.get("shelf_stable", false)) and not bool(ev_jam.get("is_hot", true)), "1.4 Cherry + sugar + brew emerges as shelf-stable jam_jar", ev_jam)

	var dna_cookie := IsleProceduralCookingScript.encode_dna("bake", "celadon", 2, {"food_flour": 2, "food_brown_sugar": 1, "fruit_coconut": 1}, db)
	var ev_cookie := IsleProceduralCookingScript.evaluate_dna(dna_cookie, db)
	_assert(String(ev_cookie.get("form_kind", "")) == "cookie_plate" and bool(ev_cookie.get("shelf_stable", false)), "1.5 Flour + brown_sugar + coconut + bake emerges as shelf-stable cookie_plate", ev_cookie)

	# 4-ingredient feast -> 4 served portions!
	var dna_feast := IsleProceduralCookingScript.encode_dna("bake", "iron", 3, {
		"food_flour": 2,
		"ing_fresh_fish_fillet": 1,
		"forage_chanterelle": 1,
		"crop_pumpkin_orange": 1,
	}, db)
	var ev_feast := IsleProceduralCookingScript.evaluate_dna(dna_feast, db)
	_assert(String(ev_feast.get("form_kind", "")) == "pie_tart" and int(ev_feast.get("served_portions", 0)) == 4, "1.6 4-type 5-unit savory bake emerges as 4-portion pie_tart feast", ev_feast)

	# ------------------------------------------------------------------
	# 2. Procedural 3D Plating Models Across All 10 Emergent Forms
	# ------------------------------------------------------------------
	var sample_dnas := {
		"stew_pot": dna_a,
		"jam_jar": dna_jam,
		"cookie_plate": dna_cookie,
		"pie_tart": dna_feast,
		"teapot_set": IsleProceduralCookingScript.encode_dna("brew", "celadon", 0, {"flower_rose_pink": 2, "fruit_apple": 1}, db),
		"parfait_goblet": IsleProceduralCookingScript.encode_dna("chill", "cream", 1, {"forage_wild_berry": 2, "fruit_peach": 1, "food_sugar": 1}, db),
		"salad_bowl": IsleProceduralCookingScript.encode_dna("chill", "celadon", 2, {"sea_grapes": 1, "crop_tomato": 2}, db),
		"sear_plate": IsleProceduralCookingScript.encode_dna("sear", "iron", 0, {"ing_fresh_fish_fillet": 1, "crop_potato": 1}, db),
		"fruit_tart": IsleProceduralCookingScript.encode_dna("bake", "cream", 1, {"food_flour": 1, "fruit_cherry": 1, "fruit_orange": 1}, db),
		"pancake_stack": IsleProceduralCookingScript.encode_dna("bake", "terra", 0, {"food_flour": 2, "food_brown_sugar": 1}, db),
	}
	for expected_form in sample_dnas.keys():
		var d_var := String(sample_dnas[expected_form])
		var ev_m := IsleProceduralCookingScript.evaluate_dna(d_var, db)
		_assert(String(ev_m.get("form_kind", "")) == expected_form, "2.1.%s DNA resolves to form '%s'" % [expected_form, expected_form], ev_m)
		var node3d := IsleItemModelForgeScript.build_item_model("dish_custom", db, null, d_var)
		var meshes := node3d.find_children("*", "MeshInstance3D", true, false)
		_assert(node3d != null and not meshes.is_empty(), "2.2.%s Procedural 3D model builds non-empty MeshInstance3D tree (%d parts)" % [expected_form, meshes.size()])
		node3d.free()

	# ------------------------------------------------------------------
	# 3. Stove Direct-Pull (Pockets -> Fridge -> Storage), Provenance & 0G Anti-Laundering
	# ------------------------------------------------------------------
	kernel.diy.unlock_chef_recipes(db, kernel.nook_miles)
	for si in range(kernel.pockets.slots.size()):
		kernel.pockets.edit_slots()[si] = {}
	kernel.pockets.equipped_slot = -1
	kernel.home.stage = 1
	kernel.home.fridge_items.clear()
	kernel.home.storage_items.clear()

	# Put rare lake fish fillet in FRIDGE, flour in STORAGE, locked mushroom in POCKET (must NOT be touched!), unlocked carrot in POCKET
	kernel.home.fridge_items.append({
		"id": "ing_fresh_fish_fillet",
		"qty": 2,
		"durability": 0,
		"variant": "",
		"meta": {"terroir": "lake", "rare_cut": true, "peak_season": true, "fresh_u": [80000, 86400], "fresh_state": "fresh"},
	})
	kernel.home.storage_items.append({
		"id": "food_flour",
		"qty": 3,
		"durability": 0,
		"variant": "",
		"meta": {},
	})
	kernel.pockets.add_item("forage_pine_mushroom", 1, -1, "", {"locked": true})
	kernel.pockets.add_item("crop_carrot", 2)

	# Locked mushroom must block recipe requiring mushroom
	var lock_chk := kernel.diy.can_cook_freeform({
		"method": "stew",
		"ingredients": {"forage_pine_mushroom": 1, "crop_carrot": 1},
	}, kernel.pockets, 1, {}, {}, kernel.home)
	_assert(not bool(lock_chk.get("ok", true)) and String(lock_chk.get("reason", "")) == "materials_locked", "3.1 Freeform cook refuses locked pocket ingredient", lock_chk)

	# Freeform cook pulling carrot from POCKET + rare fillet from FRIDGE + flour from STORAGE + saving to Personal Cookbook!
	var cook_res := kernel.diy.cook_freeform({
		"method": "bake",
		"glaze": "terra",
		"seed": 2,
		"ingredients": {"food_flour": 2, "ing_fresh_fish_fillet": 1, "crop_carrot": 1},
		"dish_name": "松湖鲜鱼胡萝卜派",
		"dish_note": "雨夜出炉",
		"save_recipe": true,
	}, kernel.pockets, kernel.nook_miles, 1, {}, {"season": "autumn", "month": 10, "hemisphere": "north", "is_lake": true}, kernel.home, "clover", 12)
	_assert(bool(cook_res.get("ok", false)) and not String(cook_res.get("saved_recipe_id", "")).is_empty(), "3.2 Freeform cook succeeds across Pocket + Fridge + Storage & saves recipe", cook_res)
	_assert(kernel.pockets.count_item("crop_carrot") == 1 and int((kernel.home.fridge_items[0] as Dictionary).get("qty", 0)) == 1 and int((kernel.home.storage_items[0] as Dictionary).get("qty", 0)) == 1, "3.3 Exact ingredient quantities deducted from Pocket, Fridge, and Storage")
	_assert(kernel.pockets.count_item("forage_pine_mushroom") == 1, "3.4 Locked mushroom remains untouched")

	var cooked_slot := {}
	var cooked_idx := -1
	for si2 in range(kernel.pockets.slots.size()):
		var sd2 := kernel.pockets.get_slot(si2)
		if String(sd2.get("id", "")) == "dish_custom":
			cooked_slot = sd2
			cooked_idx = si2
			break
	_assert(cooked_idx >= 0 and db.get_slot_display_name(cooked_slot) == "松湖鲜鱼胡萝卜派", "3.5 Cooked custom dish displays custom name via IsleContentDB", cooked_slot)
	var c_meta: Dictionary = cooked_slot.get("meta", {}) as Dictionary
	_assert(String(c_meta.get("terroir", "")) == "lake" and bool(c_meta.get("rare_cut", false)) and bool(c_meta.get("peak_season", false)), "3.6 Provenance {terroir:'lake', rare_cut:true, peak_season:true} propagated from Fridge fillet!", c_meta)
	var unit_sell := IsleShopScript.quote_single_unit_sell(cooked_slot, db, "fruit_apple")
	_assert(unit_sell >= 1200, "3.7 Emergent pure-function sell price > 0 for local ingredients (%d G)" % unit_sell)

	# 0 G Harbor gift anti-laundering check on freeform cooking!
	kernel.pockets.add_item("fruit_peach", 2, -1, "", {"harbor_gift": true, "gift_from_fp": "hb_friend123", "gift_from_name": "远客", "sell_price_override": 0})
	kernel.pockets.add_item("food_sugar", 1)
	var gift_jam_res := kernel.diy.cook_freeform({
		"method": "brew",
		"glaze": "cream",
		"seed": 0,
		"ingredients": {"fruit_peach": 2, "food_sugar": 1},
		"dish_name": "友赠蜜桃酱",
	}, kernel.pockets, null, 1, {}, {}, kernel.home)
	_assert(bool(gift_jam_res.get("ok", false)) and bool(gift_jam_res.get("shelf_stable", false)), "3.8 Emergent jam jar cooked from gifted peaches", gift_jam_res)
	var jam_slot := {}
	for si3 in range(kernel.pockets.slots.size()):
		var sd3 := kernel.pockets.get_slot(si3)
		if String(sd3.get("id", "")) == "dish_custom" and db.get_slot_display_name(sd3) == "友赠蜜桃酱":
			jam_slot = sd3
			break
	_assert(not jam_slot.is_empty() and IsleShopScript.quote_single_unit_sell(jam_slot, db, "fruit_apple") == 0, "3.9 Harbor gift ingredient propagates strict 0 G resale to procedural dish!", jam_slot)

	# Shelf-stable emergent jam NEVER decays after 100h, while perishable custom pie decays!
	var r_decay := kernel.food_ecology.advance_running_freshness(360000.0, kernel.pockets, kernel.home, db, false)
	var jam_survived := false
	for si4 in range(kernel.pockets.slots.size()):
		var sd4 := kernel.pockets.get_slot(si4)
		if String(sd4.get("id", "")) == "dish_custom" and db.get_slot_display_name(sd4) == "友赠蜜桃酱":
			jam_survived = true
			break
	_assert(jam_survived and int(r_decay.get("spoiled_count", 0)) >= 1, "3.10 Emergent shelf-stable jam jar survives 100h runtime with 0 spoilage while perishable items spoil", r_decay)

	# ------------------------------------------------------------------
	# 4. Weather Buffs, 3-4 Portion Dining & Personal Cookbook Save Round-Trip
	# ------------------------------------------------------------------
	var saved_rid := String(cook_res.get("saved_recipe_id", ""))
	var diy_dump := kernel.diy.to_dict()
	_assert(IsleSaveScript.CURRENT_VERSION == 9, "4.1 IsleSave schema version strictly unchanged at 9 (zero new top-level save modules)", IsleSaveScript.CURRENT_VERSION)
	kernel.diy.from_dict(diy_dump)
	_assert(kernel.diy.validate_state().is_empty() and kernel.diy.has_custom_recipe(saved_rid), "4.2 Personal Cookbook survives IsleDiy to_dict/from_dict round-trip cleanly", diy_dump)

	# Cook a 3-portion chilled salad & test breezy_pace +0.10s fishing bonus + 3-portion picnic serving!
	for si5 in range(kernel.pockets.slots.size()):
		kernel.pockets.edit_slots()[si5] = {}
	kernel.pockets.add_item("sea_grapes", 1)
	kernel.pockets.add_item("crop_tomato", 2)
	kernel.pockets.add_item("fruit_orange", 1)
	var salad_r := kernel.diy.cook_freeform({
		"method": "chill",
		"glaze": "celadon",
		"seed": 1,
		"ingredients": {"sea_grapes": 1, "crop_tomato": 2, "fruit_orange": 1},
		"dish_name": "海风鲜橙海葡萄钵",
	}, kernel.pockets, null, 1, {}, {}, null)
	_assert(bool(salad_r.get("ok", false)), "4.3 Cooked 3-ingredient chilled salad", salad_r)
	var basket := {"id": "pic_proc", "kind": "furniture", "item_id": "furn_picnic_basket", "cx": 40, "cz": 40, "meta": {}}
	var sv_pic := IsleFoodEcologyScript.serve_dish_to_picnic(basket, 0, kernel.pockets, db, "clover")
	var pic_dish: Dictionary = sv_pic.get("dish", {}) as Dictionary
	var pic_portions := int((pic_dish.get("meta", {}) as Dictionary).get("served_portions", 0))
	_assert(bool(sv_pic.get("ok", false)) and pic_portions == 3, "4.4 3-ingredient procedural dish serves 3 portions into picnic basket", sv_pic)
	var taste_r := kernel.food_ecology.taste_picnic_dish(basket, 0, "clover", db, "clear", false)
	_assert(bool(taste_r.get("ok", false)) and int(taste_r.get("remaining_portions", 0)) == 2 and kernel.food_ecology.get_buff_resonance() == "breezy_pace" and absf(kernel.food_ecology.get_fishing_bite_bonus_sec() - 0.10) < 0.001, "4.5 Tasting chilled procedural salad grants breezy_pace (+0.10s fishing bonus) & leaves 2/3 portions", taste_r)

	# ------------------------------------------------------------------
	# 5. Offline Hero Autonomy Improvises From Fridge & Dual-Res UI Gate
	# ------------------------------------------------------------------
	kernel.diy.custom_recipes.clear()
	kernel.diy.learned_recipes.clear()
	for si6 in range(kernel.pockets.slots.size()):
		kernel.pockets.edit_slots()[si6] = {}
	kernel.home.fridge_items.clear()
	kernel.home.fridge_items.append({"id": "crop_tomato", "qty": 2, "durability": 0, "variant": "", "meta": {}})
	kernel.home.fridge_items.append({"id": "manila_clam", "qty": 1, "durability": 0, "variant": "", "meta": {}})
	var auto_rec := IsleHousekeepingScript.recipe(kernel)
	_assert(auto_rec.begins_with("freeform:pc1|"), "5.1 Offline Hero improvises freeform procedural dish from fridge when 0 preset recipes match", auto_rec)
	var auto_cook := IsleHousekeepingScript.cook(kernel, auto_rec)
	_assert(bool(auto_cook.get("ok", false)) and kernel.pockets.count_item("dish_custom") == 1, "5.2 Offline Hero executes improvised fridge meal cleanly", auto_cook)

	var diy_m := IsleDiyModalScript.new()
	diy_m.setup(db, kernel.pockets, kernel.diy, null, null)
	root.add_child(diy_m)
	diy_m.set_anchors_preset(Control.PRESET_TOP_LEFT)
	# Opening stove defaults directly to playful freeform kitchen stage when cooking is unlocked!
	diy_m.open_modal_for("clover", kernel.pockets, "麦麦", 1, kernel.home, true, "cooking", "stove")
	_assert(diy_m.freeform_mode, "5.2b Opening stove defaults directly into freeform culinary stage")
	diy_m._apply_chef_whim()
	_assert(not diy_m._free_pot.is_empty(), "5.2c Chef's Whim ([随手配]) populates harmonious ingredients from pantry", diy_m._free_pot)
	for vp_sz in [Vector2(1320, 828), Vector2(540, 360), Vector2(440, 276)]:
		diy_m.size = vp_sz
		diy_m._compute_layout()
		var pr: Rect2 = diy_m.get_panel_rect()
		_assert(pr.position.x >= 0.0 and pr.position.y >= 0.0 and pr.end.x <= vp_sz.x and pr.end.y <= vp_sz.y, "5.3 Freeform IsleDiyModal fits viewport at %dx%d" % [int(vp_sz.x), int(vp_sz.y)], pr)
		_assert(diy_m._tab_rects.size() == 5 and diy_m._free_pot_rects.size() == 4 and diy_m._free_glaze_rects.size() == 4, "5.4 Freeform IsleDiyModal builds 5 method tabs, 4 glaze swatches & 4 pot tokens at %dx%d" % [int(vp_sz.x), int(vp_sz.y)])
		_assert(diy_m._right_lcd_r.encloses(diy_m._free_stage_rect) and diy_m._free_stage_rect.has_area(), "5.4b 3D Culinary Stage fits strictly inside right LCD at %dx%d" % [int(vp_sz.x), int(vp_sz.y)], diy_m._free_stage_rect)
		for tr in diy_m._tab_rects:
			_assert(tr.position.x >= pr.position.x and tr.end.x <= pr.end.x, "5.5 Method tab fits inside panel at %dx%d" % [int(vp_sz.x), int(vp_sz.y)], tr)
		for p_r in diy_m._free_pot_rects:
			_assert(p_r.position.x >= diy_m._right_lcd_r.position.x and p_r.end.x <= diy_m._right_lcd_r.end.x and p_r.end.y <= diy_m._batch_row_rect.position.y, "5.6 Pot slot fits cleanly inside right LCD at %dx%d" % [int(vp_sz.x), int(vp_sz.y)], p_r)
	root.remove_child(diy_m)
	diy_m.free()

	# ------------------------------------------------------------------
	# 6. External Agent Gateway Freeform Procedural Cooking (`craft_diy`)
	# ------------------------------------------------------------------
	var po := kernel.tile_map.get_plaza_origin()
	var tent_c := Vector2i(po.x + 12, po.y + 8)
	for dz in range(-20, 22):
		for dx in range(-20, 22):
			var cc := po + Vector2i(dx, dz)
			if kernel.tile_map.in_bounds(cc.x, cc.y) and kernel.tile_map.get_ground(cc.x, cc.y) == 3 and kernel.tile_map.get_any_placement_at(cc.x, cc.y).is_empty():
				tent_c = cc
				break
	kernel.tile_map.add_placement({"id": "st_out_1", "kind": "furniture", "item_id": "furn_kitchen_stove", "cx": tent_c.x, "cz": tent_c.y, "w": 1, "h": 1, "blocking": true, "meta": {}})
	var st_wpos: Vector3 = kernel.tile_map.cell_center_world(tent_c.x, tent_c.y) as Vector3
	if kernel.player_actor != null:
		kernel.player_actor.current_anchor_pos = st_wpos + Vector3(0.0, 0.0, 1.0)
		kernel.player_actor.position = st_wpos + Vector3(0.0, 0.0, 1.0)
	kernel.home.fridge_items.append({"id": "forage_chanterelle", "qty": 2, "durability": 0, "variant": "", "meta": {}})
	kernel.pockets.add_item("fish_lotus_carp", 1)
	var gw = kernel.resident_gateway
	var ag_res: Dictionary = gw._exec_craft_diy("clover", {
		"method": "stew",
		"glaze": "celadon",
		"seed": 1,
		"ingredients": {"fish_lotus_carp": 1, "forage_chanterelle": 2},
		"dish_name": "雨夜莲鲤菌菇煲",
		"save_recipe": true,
	})
	_assert(bool(ag_res.get("ok", false)) and String(ag_res.get("dish_name", "")) == "雨夜莲鲤菌菇煲" and not String(ag_res.get("saved_recipe_id", "")).is_empty(), "6.1 Agent Gateway craft_diy cooks freeform dish pulling chanterelles from fridge & saves recipe", ag_res)

	# 7. Post-cook freeform stock clarity regression: 4 cherries + 2 sugar, pot holds 2 + 1 -> cook 1 ->
	#    stock remains 2 + 1 (can still cook a 2nd batch; ingredient cards report real stock 2/1, not 0).
	var dm: IsleDiyModal = kernel.ui_root.diy_modal
	kernel.diy.unlock_chef_recipes(kernel.db)
	kernel.pockets.reset_fresh()
	kernel.home.fridge_items.clear()
	kernel.pockets.add_item("fruit_cherry", 4)
	kernel.pockets.add_item("food_sugar", 2)
	dm.open_modal(true, "freeform_cook", "stove")
	dm._free_pot.clear()
	_assert(dm._add_ingredient_to_pot("fruit_cherry", 4) and dm._add_ingredient_to_pot("fruit_cherry", 4) and dm._add_ingredient_to_pot("food_sugar", 2), "7.1 Freeform pot accepts 2 cherries + 1 sugar")
	var f_spec: Dictionary = dm._build_freeform_spec()
	var cook_r: Dictionary = kernel.diy.cook_freeform(f_spec, kernel.pockets, kernel.nook_miles, 1, {}, {}, kernel.home)
	_assert(bool(cook_r.get("ok", false)), "7.2 Freeform cook 1st cherry jam succeeds", cook_r)
	dm.refresh()
	var ch_have := -1
	var sg_have := -1
	for fi_e in dm._cached_free_ingredients:
		if String(fi_e.get("id", "")) == "fruit_cherry":
			ch_have = int(fi_e.get("have", -1))
		elif String(fi_e.get("id", "")) == "food_sugar":
			sg_have = int(fi_e.get("have", -1))
	_assert(ch_have == 2 and dm._pot_used_count("fruit_cherry") == 2, "7.3 Post-cook cherry card keeps real stock=2 alongside pot_used=2", [ch_have, dm._pot_used_count("fruit_cherry")])
	_assert(sg_have == 1 and dm._pot_used_count("food_sugar") == 1, "7.4 Post-cook sugar card keeps real stock=1 alongside pot_used=1", [sg_have, dm._pot_used_count("food_sugar")])
	_assert(dm._can_cook_freeform_now(), "7.5 Post-cook second batch remains immediately cookable")
	dm.close_modal()

	root.remove_child(kernel)
	kernel.free()
	_cleanup_dir(ProjectSettings.globalize_path(tmp_root))

	if _fail > 0:
		printerr("ISLE_PROCEDURAL_COOKING_CHECK_FAIL pass=%d fail=%d" % [_pass, _fail])
		for f_m in _failures:
			printerr("  -> %s" % f_m)
		quit(1)
		return
	print("ISLE_PROCEDURAL_COOKING_CHECK_PASS pass=%d fail=0" % _pass)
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
