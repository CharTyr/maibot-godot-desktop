extends SceneTree
## Mai Valley · 烹饪、泡茶、半成品续作权限、保护鱼拦截与茶温冷却加热无头回归检查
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


func _run() -> void:
	_test_recipes_catalog()
	_test_protected_fish_and_ingredient_permissions()
	_test_semi_finished_interrupt_resume_and_journal_honesty()
	_test_tea_cooling_reheating_and_servings()
	print("COOKING_CHECK %d checks, %d failures" % [checks, failures])
	quit(1 if failures > 0 else 0)


func _make_item(iid: String, kind: String, owner_id: String, scope: String = "private", extra_state: Dictionary = {}, def_id: String = "") -> Dictionary:
	return {
		"item_id": iid,
		"kind": kind,
		"definition_id": def_id if not def_id.is_empty() else kind,
		"title": iid,
		"block_id": "prop_bread_basket",
		"owner_scope": scope,
		"owner_id": owner_id,
		"state": extra_state.duplicate(true),
	}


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

	# 首次钓获的鲤鱼自动 protected = true -> 烹饪必须严格拒绝！
	var carp_spec: Dictionary = gen.generate_fish("goldspot_carp", 301, false, "normal")
	var protected_fish: Dictionary = gen.build_fish_item_spec(carp_spec, "clover", "clover")
	protected_fish["item_id"] = "item_carp_first"
	enc.record_catch(carp_spec, "clover", "res://starter_world/01_starter_island.json", "item_carp_first", 1700005000, protected_fish)
	_check(bool((protected_fish["state"] as Dictionary).get("protected", false)), "first carp marked protected = true")

	var mint_item: Dictionary = _make_item("item_mint_01", "herb", "clover", "private", {"species_id": "herb_mint"})
	var try_prot: Dictionary = ck.start_cooking({
		"actor_id": "clover",
		"recipe_id": "baked_carp",
		"station_uid": "stove_01",
		"ingredients": [protected_fish, mint_item],
	})
	_check(not bool(try_prot["ok"]) and String(try_prot["reason"]) == "protected_fish", "cooking strictly refuses protected == true fish")

	# 观赏鱼（edible == false）也必须拒绝烹饪
	var koi_spec: Dictionary = gen.generate_fish("amber_koi", 302, false, "normal")
	var inedible_fish: Dictionary = gen.build_fish_item_spec(koi_spec, "clover", "clover")
	inedible_fish["item_id"] = "item_koi_ornamental"
	var try_inedible: Dictionary = ck.start_cooking({
		"actor_id": "clover",
		"recipe_id": "baked_carp",
		"station_uid": "stove_01",
		"ingredients": [inedible_fish, mint_item],
	})
	_check(not bool(try_inedible["ok"]) and String(try_inedible["reason"]) == "inedible_fish", "cooking refuses non-edible ornamental fish")

	# 未获授权的他人私有食材必须拒绝
	var mochi_herb: Dictionary = _make_item("item_mint_mochi", "herb", "mochi", "private", {"species_id": "herb_mint"})
	var try_unauth: Dictionary = ck.start_cooking({
		"actor_id": "clover",
		"recipe_id": "herb_tea",
		"station_uid": "stove_01",
		"ingredients": [mochi_herb],
	})
	_check(not bool(try_unauth["ok"]) and String(try_unauth["reason"]) == "owner_permission_required", "cannot cook with another resident's private ingredient")

	# 未受保护的可食用普通鱼 + 自有薄荷 -> 正常开火
	var carp_spec2: Dictionary = gen.generate_fish("goldspot_carp", 303, false, "normal")
	carp_spec2["length_mm"] = 300
	var normal_fish: Dictionary = gen.build_fish_item_spec(carp_spec2, "clover", "clover")
	normal_fish["item_id"] = "item_carp_cookable"
	var ok_cook: Dictionary = ck.start_cooking({
		"actor_id": "clover",
		"recipe_id": "baked_carp",
		"station_uid": "stove_01",
		"ingredients": [normal_fish, mint_item],
	})
	_check(bool(ok_cook["ok"]), "unprotected edible fish cooks cleanly")

	# 炉灶占用拦截
	var household_herb: Dictionary = _make_item("item_mint_hh", "herb", "mochi", "household", {"species_id": "herb_mint"})
	var busy_stove: Dictionary = ck.start_cooking({
		"actor_id": "mochi",
		"recipe_id": "herb_tea",
		"station_uid": "stove_01",
		"ingredients": [household_herb],
	})
	_check(not bool(busy_stove["ok"]) and String(busy_stove["reason"]) == "station_occupied", "occupied stove blocks conflicting start_cooking")


func _test_semi_finished_interrupt_resume_and_journal_honesty() -> void:
	var ck = CookingAct.new(true)
	var ledger = ItemLedger.new()
	var jl = JournalLedger.new()

	var apple: Dictionary = _make_item("item_apple_01", "fruit", "clover", "private", {"species_id": "apple"})
	var flour: Dictionary = _make_item("item_flour_01", "pantry", "clover", "household", {"category": "pantry"}, "flour")

	var st: Dictionary = ck.start_cooking({
		"actor_id": "clover",
		"recipe_id": "apple_tart",
		"station_uid": "stove_02",
		"cook_time_s": 10.0,
		"ingredients": [apple, flour],
	}, ledger)
	_check(bool(st["ok"]), "apple_tart starts cooking")
	var did: String = String(st["dish_id"])
	_check(jl.entries.is_empty(), "starting cooking writes ZERO finished entries to journal")

	# 推进 5 秒（50%）-> 仍为半成品，绝不写入完成手帐
	var mid: Dictionary = ck.advance_cooking(did, 5.0, ledger, jl, 1700010000)
	_check(bool(mid["ok"]) and not bool(mid["completed"]), "halfway dish is still in-progress")
	_check(absf(float(mid["cooking_progress"]) - 0.5) < 0.01, "cooking_progress accurately tracks 0.5")
	_check(jl.entries.is_empty(), "in-progress cooking writes ZERO finished entries to journal")

	# 中断烹饪：保留精确 0.5 进度，不写完成手帐
	var intr: Dictionary = ck.interrupt_cooking(did, "doorbell")
	_check(bool(intr["ok"]) and absf(float(intr["cooking_progress"]) - 0.5) < 0.01, "interrupted semi-finished dish preserves 0.5 progress")
	_check(jl.entries.is_empty(), "interrupted cooking writes ZERO finished entries to journal")

	# 他人在主人离线时尝试续作 -> 严格拒绝 owner_offline
	var off_try: Dictionary = ck.resume_cooking(did, "mochi", false, false)
	_check(not bool(off_try["ok"]) and String(off_try["reason"]) == "owner_offline", "cannot resume another's semi-finished dish when owner is offline")

	# 他人在主人在线但未同意时尝试续作 -> 严格拒绝 owner_consent_required
	var noconsent_try: Dictionary = ck.resume_cooking(did, "mochi", false, true)
	_check(not bool(noconsent_try["ok"]) and String(noconsent_try["reason"]) == "owner_consent_required", "cannot resume another's semi-finished dish without consent")

	# 获得在线主人同意后协作续作 -> 从 0.5 继续推进到 1.0 并完成成菜！
	var collab_ok: Dictionary = ck.resume_cooking(did, "mochi", true, true)
	_check(bool(collab_ok["ok"]) and absf(float(collab_ok["cooking_progress"]) - 0.5) < 0.01, "consented collaborator resumes from preserved 0.5 progress")

	var done: Dictionary = ck.advance_cooking(did, 5.2, ledger, jl, 1700010100)
	_check(bool(done["ok"]) and bool(done["completed"]), "resumed cooking completes into finished apple_tart")
	var fin_item: Dictionary = done["item"]
	_check(String(fin_item["creator_id"]) == "clover" and (fin_item["co_creators"] as Array).has("mochi"), "finished item preserves creator_id and co_creators")
	_check(int((fin_item["state"] as Dictionary)["servings_left"]) == 2, "apple_tart yields 2 servings")
	_check(jl.entries.size() == 1 and String(jl.entries[0]["outcome"]) == "completed", "journal receives 1 factual completed entry ONLY after completion")
	_check(not ck.is_station_occupied("stove_02"), "stove reservation released on completion")

	# 取消半成品绝不写手帐
	var carrot: Dictionary = _make_item("item_carrot_01", "ingredient", "clover", "private", {"species_id": "carrot"})
	var st2: Dictionary = ck.start_cooking({"actor_id": "clover", "recipe_id": "carrot_soup", "station_uid": "stove_02", "ingredients": [carrot]})
	ck.advance_cooking(String(st2["dish_id"]), 3.0, ledger, jl, 1700010200)
	ck.cancel_cooking(String(st2["dish_id"]))
	_check(jl.entries.size() == 1, "cancelled cooking writes ZERO entries to journal")
	_check(not ck.is_station_occupied("stove_02"), "cancelled cooking frees stove reservation")


func _test_tea_cooling_reheating_and_servings() -> void:
	var ck = CookingAct.new(true)
	var ledger = ItemLedger.new()
	var jl = JournalLedger.new()

	var mint: Dictionary = _make_item("item_mint_tea", "herb", "clover", "private", {"species_id": "herb_mint"})
	var st: Dictionary = ck.start_cooking({"actor_id": "clover", "recipe_id": "herb_tea", "station_uid": "stove_tea", "cook_time_s": 2.0, "ingredients": [mint]}, ledger)
	var done: Dictionary = ck.advance_cooking(String(st["dish_id"]), 2.5, ledger, jl, 1700020000)
	var tea_item: Dictionary = done["item"]
	_check(String(tea_item["kind"]) == "tea", "herb_tea creates real tea item")
	_check(int((tea_item["state"] as Dictionary)["brewed_at_unix"]) == 1700020000, "tea preserves brewed_at_unix")
	_check(float((tea_item["state"] as Dictionary)["temp_c"]) >= 75.0, "freshly brewed tea starts hot")

	# 温和变凉（不腐坏消失），随后可重新加热
	var cool_res: Dictionary = ck.cool_drink(tea_item, 900.0, 22.0, ledger)
	_check(bool(cool_res["ok"]) and float(cool_res["temp_c"]) < 42.0 and bool(cool_res["needs_reheat"]), "tea cools gently toward ambient temperature")
	var reheat_res: Dictionary = ck.reheat_drink(tea_item, 76.0, 1700021000, ledger)
	_check(bool(reheat_res["ok"]) and float(reheat_res["temp_c"]) >= 75.0, "reheat_drink restores warm temperature cleanly")

	# 2 份茶水依次饮用后，第 3 次取用被拒绝
	var s1: Dictionary = ck.take_serving(tea_item, "clover", ledger)
	var s2: Dictionary = ck.take_serving(tea_item, "mochi", ledger)
	var s3: Dictionary = ck.take_serving(tea_item, "yuzu", ledger)
	_check(bool(s1["ok"]) and int(s1["servings_left"]) == 1, "first tea serving leaves 1")
	_check(bool(s2["ok"]) and int(s2["servings_left"]) == 0, "second tea serving leaves 0")
	_check(not bool(s3["ok"]) and String(s3["reason"]) == "no_servings_left", "third serving cleanly rejected when empty")

	# 导出/导入往返
	var exported: Dictionary = ck.export_state()
	var ck2 = CookingAct.new(true)
	ck2.import_state(exported)
	_check(ck2.completed_dishes.size() == ck.completed_dishes.size(), "cooking export/import preserves completed dishes")
