extends SceneTree
## Mai Valley · 烹饪、泡茶、原料预留/取消退还、满包出锅保护、保护鱼拦截与茶温无头回归检查（G5）
## 运行:
##   godot --headless --audio-driver Dummy --path valley/godot --script res://tools/cooking_check.gd

const CookingAct = preload("res://scripts/valley_cooking_activity.gd")
const FishGen = preload("res://scripts/valley_fish_generator.gd")
const FishEnc = preload("res://scripts/valley_fish_encyclopedia.gd")
const ItemLedger = preload("res://scripts/valley_item_ledger.gd")
const JournalLedger = preload("res://scripts/valley_journal_ledger.gd")

var checks: int = 0
var failures: int = 0


func _initialize() -> void:
	call_deferred("_run")


func _check(cond: bool, label: String) -> void:
	checks += 1
	if cond:
		print("PASS ", label)
	else:
		failures += 1
		push_error("FAIL " + label)
		print("FAIL ", label)


func _check_ledger_valid(ledger, ctx: String) -> void:
	var v: Dictionary = ItemLedger.validate_items_dict(ledger.serialize_items())
	_check(bool(v.get("ok", false)), "ledger valid after %s (%s)" % [ctx, String(v.get("reason", ""))])


func _create_bp_item(ledger, iid: String, kind: String, owner_id: String, scope: String = "private", extra_state: Dictionary = {}, def_id: String = "") -> Dictionary:
	var slot_i: int = ledger.find_free_backpack_slot(owner_id)
	var cr: Dictionary = ledger.create_item({
		"item_id": iid,
		"kind": kind,
		"definition_id": def_id if not def_id.is_empty() else kind,
		"title": iid,
		"block_id": "prop_bread_basket",
		"owner_scope": scope,
		"owner_id": owner_id,
		"location": {"kind": "backpack", "holder_id": owner_id, "slot_idx": slot_i},
		"state": extra_state.duplicate(true),
	})
	_check(bool(cr.get("ok", false)), "ledger create %s" % iid)
	return cr.get("item", {}) as Dictionary


func _run() -> void:
	_test_recipes_catalog()
	_test_protected_fish_and_ingredient_permissions()
	_test_reserve_cancel_full_backpack_and_finish_cycle()
	_test_tea_cooling_reheating_and_servings()
	print("COOKING_CHECK %d checks, %d failures" % [checks, failures])
	quit(1 if failures > 0 else 0)


func _test_recipes_catalog() -> void:
	var ck = CookingAct.new(true)
	var rlist: Array[Dictionary] = ck.list_recipes()
	_check(rlist.size() >= 6, "recipes.json loads >= 6 cozy dishes/drinks (%d)" % rlist.size())
	var raw_json: String = FileAccess.get_file_as_string("res://assets/gameplay/recipes.json")
	_check(not ("#000000" in raw_json.to_lower()), "recipes.json has zero #000000")
	for req_r in ["apple_tart", "herb_tea", "baked_carp", "strawberry_toast", "carrot_soup", "wildflower_salad"]:
		_check(not ck.get_recipe(req_r).is_empty(), "recipes.json defines '%s'" % req_r)


func _test_protected_fish_and_ingredient_permissions() -> void:
	var ck = CookingAct.new(true)
	var gen = FishGen.new(true)
	var enc = FishEnc.new()
	var ledger = ItemLedger.new()

	# 首次钓获的鲤鱼入账本并打上 protected = true -> 烹饪严格拒绝！
	var carp_spec: Dictionary = gen.generate_fish("goldspot_carp", 301, false, "normal")
	var prot_spec: Dictionary = gen.build_fish_item_spec(carp_spec, "clover", "clover")
	prot_spec["item_id"] = "item_carp_first"
	prot_spec["location"] = {"kind": "backpack", "holder_id": "clover", "slot_idx": 0}
	ledger.create_item(prot_spec)
	enc.record_catch(carp_spec, "clover", "res://starter_world/01_starter_island.json", "item_carp_first", 1700005000, {}, ledger)
	_check(bool((ledger.get_item("item_carp_first")["state"] as Dictionary).get("protected", false)), "first carp marked protected = true in ledger")

	_create_bp_item(ledger, "item_mint_01", "herb", "clover", "private", {"species_id": "herb_mint"})
	var try_prot: Dictionary = ck.start_cooking({
		"actor_id": "clover",
		"recipe_id": "baked_carp",
		"station_uid": "stove_01",
		"ingredient_ids": ["item_carp_first", "item_mint_01"],
	}, ledger)
	_check(not bool(try_prot["ok"]) and String(try_prot["reason"]) == "protected_fish", "cooking strictly refuses protected == true fish")

	# 观赏鱼（edible == false）拒绝烹饪
	var koi_spec: Dictionary = gen.generate_fish("amber_koi", 302, false, "normal")
	var koi_item_spec: Dictionary = gen.build_fish_item_spec(koi_spec, "clover", "clover")
	koi_item_spec["item_id"] = "item_koi_ornamental"
	koi_item_spec["location"] = {"kind": "backpack", "holder_id": "clover", "slot_idx": ledger.find_free_backpack_slot("clover")}
	ledger.create_item(koi_item_spec)
	var try_inedible: Dictionary = ck.start_cooking({
		"actor_id": "clover",
		"recipe_id": "baked_carp",
		"station_uid": "stove_01",
		"ingredient_ids": ["item_koi_ornamental", "item_mint_01"],
	}, ledger)
	_check(not bool(try_inedible["ok"]) and String(try_inedible["reason"]) == "inedible_fish", "cooking refuses non-edible ornamental fish")

	# 他人背包中的私有食材必须被拦截（拒绝伪造/盗用）
	_create_bp_item(ledger, "item_mint_mochi", "herb", "mochi", "private", {"species_id": "herb_mint"})
	var try_unauth: Dictionary = ck.start_cooking({
		"actor_id": "clover",
		"recipe_id": "herb_tea",
		"station_uid": "stove_01",
		"ingredient_ids": ["item_mint_mochi"],
	}, ledger)
	_check(not bool(try_unauth["ok"]) and String(try_unauth["reason"]) in ["not_possessed", "owner_permission_required"], "cannot cook with another resident's private ingredient")

	# 未在账本中的虚假食材 ID 必须被拦截
	var try_phantom: Dictionary = ck.start_cooking({
		"actor_id": "clover",
		"recipe_id": "herb_tea",
		"station_uid": "stove_01",
		"ingredient_ids": ["phantom_herb_999"],
	}, ledger)
	_check(not bool(try_phantom["ok"]) and String(try_phantom["reason"]) == "item_not_found", "rejects fabricated ingredient not present in ledger")

	# 未受保护可食用鱼 + 自有薄荷 -> 开火并预留原料
	var carp_spec2: Dictionary = gen.generate_fish("goldspot_carp", 303, false, "normal")
	carp_spec2["length_mm"] = 300
	var norm_spec: Dictionary = gen.build_fish_item_spec(carp_spec2, "clover", "clover")
	norm_spec["item_id"] = "item_carp_cookable"
	norm_spec["location"] = {"kind": "backpack", "holder_id": "clover", "slot_idx": ledger.find_free_backpack_slot("clover")}
	ledger.create_item(norm_spec)
	var ok_cook: Dictionary = ck.start_cooking({
		"actor_id": "clover",
		"recipe_id": "baked_carp",
		"station_uid": "stove_01",
		"ingredient_ids": ["item_carp_cookable", "item_mint_01"],
	}, ledger)
	_check(bool(ok_cook["ok"]), "unprotected edible fish starts cooking cleanly")
	_check(not ledger.get_item("item_carp_cookable").is_empty(), "start_cooking reserves rather than immediately consuming fish")
	_check(String((ledger.get_item("item_carp_cookable")["state"] as Dictionary).get("reserved_by_dish", "")) == String(ok_cook["dish_id"]), "reserved_by_dish set on ingredient in ledger")
	_check_ledger_valid(ledger, "after reserving baked_carp ingredients")

	# 已被预留的原料绝不能同时用于第二道菜！
	var dup_use: Dictionary = ck.start_cooking({
		"actor_id": "clover",
		"recipe_id": "herb_tea",
		"station_uid": "stove_02",
		"ingredient_ids": ["item_mint_01"],
	}, ledger)
	_check(not bool(dup_use["ok"]) and String(dup_use["reason"]) == "ingredient_reserved", "already-reserved ingredient cannot be double-booked")

	# 炉灶占用拦截
	_create_bp_item(ledger, "item_mint_mochi_hh", "herb", "mochi", "household", {"species_id": "herb_mint"})
	var busy_stove: Dictionary = ck.start_cooking({
		"actor_id": "mochi",
		"recipe_id": "herb_tea",
		"station_uid": "stove_01",
		"ingredient_ids": ["item_mint_mochi_hh"],
	}, ledger)
	_check(not bool(busy_stove["ok"]) and String(busy_stove["reason"]) == "station_occupied", "occupied stove blocks conflicting start_cooking")


func _test_reserve_cancel_full_backpack_and_finish_cycle() -> void:
	var ck = CookingAct.new(true)
	var ledger = ItemLedger.new()
	var jl = JournalLedger.new()

	_create_bp_item(ledger, "item_apple_01", "fruit", "clover", "private", {"species_id": "apple"})
	_create_bp_item(ledger, "item_flour_01", "pantry", "clover", "household", {"category": "pantry"}, "flour")
	_check_ledger_valid(ledger, "created apple & flour")

	# 1. 开火 -> 取消 -> 原料完好退还，手帐零条目！
	var st_cancel: Dictionary = ck.start_cooking({
		"actor_id": "clover",
		"recipe_id": "apple_tart",
		"station_uid": "stove_02",
		"cook_time_s": 10.0,
		"ingredient_ids": ["item_apple_01", "item_flour_01"],
	}, ledger)
	_check(bool(st_cancel["ok"]), "apple_tart starts cooking (for cancel test)")
	var cancel_did: String = String(st_cancel["dish_id"])
	ck.advance_cooking(cancel_did, 4.0, ledger, jl, 1700009000)
	var cancel_res: Dictionary = ck.cancel_cooking(cancel_did, ledger)
	_check(bool(cancel_res["ok"]), "cancel_cooking succeeds")
	_check(not ledger.get_item("item_apple_01").is_empty() and not ledger.get_item("item_flour_01").is_empty(), "cancelling cooking loses ZERO ingredients")
	_check(String((ledger.get_item("item_apple_01")["state"] as Dictionary).get("reserved_by_dish", "")) == "", "cancelled ingredient reservation cleanly cleared")
	_check(jl.entries.is_empty(), "cancelled cooking writes ZERO entries to journal")
	_check(not ck.is_station_occupied("stove_02"), "cancelled cooking frees stove")
	_check_ledger_valid(ledger, "after cancel_cooking")

	# 2. 重新开火 -> 推进 50% -> 中断 -> 权限续作校验
	var st: Dictionary = ck.start_cooking({
		"actor_id": "clover",
		"recipe_id": "apple_tart",
		"station_uid": "stove_02",
		"cook_time_s": 10.0,
		"ingredient_ids": ["item_apple_01", "item_flour_01"],
	}, ledger)
	_check(bool(st["ok"]), "apple_tart restarts using released ingredients")
	var did: String = String(st["dish_id"])

	var mid: Dictionary = ck.advance_cooking(did, 5.0, ledger, jl, 1700010000)
	_check(bool(mid["ok"]) and not bool(mid["completed"]) and absf(float(mid["cooking_progress"]) - 0.5) < 0.01, "halfway dish preserves 0.5 progress")
	_check(jl.entries.is_empty(), "in-progress cooking writes ZERO journal entries")

	var intr: Dictionary = ck.interrupt_cooking(did, "doorbell")
	_check(bool(intr["ok"]) and absf(float(intr["cooking_progress"]) - 0.5) < 0.01, "interrupted semi-finished dish preserves 0.5 progress")

	var off_try: Dictionary = ck.resume_cooking(did, "mochi", false, false)
	_check(not bool(off_try["ok"]) and String(off_try["reason"]) == "owner_offline", "cannot resume another's dish when owner offline")
	var noconsent_try: Dictionary = ck.resume_cooking(did, "mochi", false, true)
	_check(not bool(noconsent_try["ok"]) and String(noconsent_try["reason"]) == "owner_consent_required", "cannot resume another's dish without consent")
	var collab_ok: Dictionary = ck.resume_cooking(did, "mochi", true, true)
	_check(bool(collab_ok["ok"]), "consented collaborator resumes from 0.5")

	# 3. G5-2 & G5-3 满包出锅前置检查：塞满全部 20 格背包后推进至 100% -> 干净失败，原料不扣、手帐零假条目！
	var filler_ids: Array[String] = []
	for s in range(ItemLedger.BACKPACK_CAPACITY):
		if not ledger.get_backpack_item_at_slot("clover", s).is_empty():
			continue
		var fid: String = "filler_slot_%d" % s
		ledger.create_item({
			"item_id": fid,
			"kind": "prop",
			"title": fid,
			"block_id": "prop_book_stack",
			"owner_scope": "private",
			"owner_id": "clover",
			"location": {"kind": "backpack", "holder_id": "clover", "slot_idx": s},
			"state": {},
		})
		filler_ids.append(fid)
	_check_ledger_valid(ledger, "backpack filled before finish_cooking")

	var full_finish: Dictionary = ck.advance_cooking(did, 5.2, ledger, jl, 1700010050)
	_check(not bool(full_finish["ok"]) and String(full_finish["reason"]) == "backpack_full", "finish_cooking cleanly fails when backpack is full")
	_check(not ledger.get_item("item_apple_01").is_empty() and not ledger.get_item("item_flour_01").is_empty(), "failed full-backpack finish does NOT consume reserved ingredients")
	_check(jl.entries.is_empty(), "failed full-backpack finish writes ZERO phantom journal entries")
	_check_ledger_valid(ledger, "after full-backpack finish refusal")

	# 腾出 1 格后再次调用 finish_cooking -> 正式扣除原料 + create_item 出锅 + 写 1 条真实手帐！
	ledger.consume_item(filler_ids[0], "clover")
	var done: Dictionary = ck.finish_cooking(did, ledger, jl, 1700010100)
	_check(bool(done["ok"]) and bool(done["completed"]), "finish_cooking succeeds once backpack space available")
	var fin_item: Dictionary = done["item"]
	var fin_id: String = String(fin_item["item_id"])
	_check(not ledger.get_item(fin_id).is_empty(), "finished apple_tart exists in ledger")
	_check(ledger.get_item("item_apple_01").is_empty() and ledger.get_item("item_flour_01").is_empty(), "reserved ingredients consumed on completion")
	_check(jl.entries.size() == 1 and String(jl.entries[0]["item_id"]) == fin_id, "journal entry points to REAL item_id in ledger")
	_check(not ck.is_station_occupied("stove_02"), "stove reservation released on completion")
	_check_ledger_valid(ledger, "after finish_cooking")


func _test_tea_cooling_reheating_and_servings() -> void:
	var ck = CookingAct.new(true)
	var ledger = ItemLedger.new()
	var jl = JournalLedger.new()

	_create_bp_item(ledger, "item_mint_tea", "herb", "clover", "private", {"species_id": "herb_mint"})
	var st: Dictionary = ck.start_cooking({
		"actor_id": "clover",
		"recipe_id": "herb_tea",
		"station_uid": "stove_tea",
		"cook_time_s": 2.0,
		"ingredient_ids": ["item_mint_tea"],
	}, ledger)
	var done: Dictionary = ck.advance_cooking(String(st["dish_id"]), 2.5, ledger, jl, 1700020000)
	var tea_item: Dictionary = done["item"]
	var tea_id: String = String(tea_item["item_id"])
	_check(String(tea_item["kind"]) == "tea" and not ledger.get_item(tea_id).is_empty(), "herb_tea creates real tea item in ledger")
	_check_ledger_valid(ledger, "herb_tea brewed")

	var cool_res: Dictionary = ck.cool_drink(tea_item, 900.0, 22.0, ledger)
	_check(bool(cool_res["ok"]) and float((ledger.get_item(tea_id)["state"] as Dictionary)["temp_c"]) < 42.0, "cool_drink updates real ledger tea temp_c gently")
	_check_ledger_valid(ledger, "tea cooled")

	var reheat_res: Dictionary = ck.reheat_drink(tea_item, 76.0, 1700021000, ledger)
	_check(bool(reheat_res["ok"]) and float((ledger.get_item(tea_id)["state"] as Dictionary)["temp_c"]) >= 75.0, "reheat_drink restores real ledger tea temp_c")
	_check_ledger_valid(ledger, "tea reheated")

	var s1: Dictionary = ck.take_serving(tea_item, "clover", ledger)
	var s2: Dictionary = ck.take_serving(tea_item, "mochi", ledger)
	var s3: Dictionary = ck.take_serving(tea_item, "yuzu", ledger)
	_check(bool(s1["ok"]) and int(s1["servings_left"]) == 1, "first tea serving leaves 1 in ledger")
	_check(bool(s2["ok"]) and int(s2["servings_left"]) == 0, "second tea serving leaves 0 in ledger")
	_check(int((ledger.get_item(tea_id)["state"] as Dictionary)["servings_left"]) == 0, "real ledger servings_left == 0")
	_check(not bool(s3["ok"]) and String(s3["reason"]) == "no_servings_left", "third serving cleanly rejected when empty")
	_check_ledger_valid(ledger, "tea servings taken")

	# export_state / import_state（含空字典兼容）
	var exported: Dictionary = ck.export_state()
	var ck2 = CookingAct.new(true)
	ck2.import_state({})
	_check(ck2.completed_dishes.is_empty(), "cooking import_state({}) clears cleanly")
	ck2.import_state(exported)
	_check(ck2.completed_dishes.size() == ck.completed_dishes.size(), "cooking export/import preserves completed dishes")
