extends SceneTree
## Mai Valley · 钓鱼系统、程序化鱼类、共享图鉴、真实 8 格鱼篓与放养鱼塘无头回归检查（G5）
## 运行:
##   godot --headless --audio-driver Dummy --path valley/godot --script res://tools/fishing_check.gd

const FishGen = preload("res://scripts/valley_fish_generator.gd")
const FishEnc = preload("res://scripts/valley_fish_encyclopedia.gd")
const FishingAct = preload("res://scripts/valley_fishing_activity.gd")
const ItemLedger = preload("res://scripts/valley_item_ledger.gd")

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


func _create_creel_in_ledger(ledger, creel_id: String, owner_id: String, slot_idx: int = 0) -> Dictionary:
	return ledger.create_item({
		"item_id": creel_id,
		"kind": "container",
		"definition_id": "fish_creel",
		"title": "编织溪鱼篓",
		"block_id": "prop_bread_basket",
		"owner_scope": "private",
		"owner_id": owner_id,
		"is_container": true,
		"container_capacity": 8,
		"location": {"kind": "backpack", "holder_id": owner_id, "slot_idx": slot_idx},
		"state": {"is_container": true, "container_capacity": 8, "container_role": "fish_creel"},
	})


func _fill_backpack(ledger, holder_id: String) -> void:
	for s in range(ItemLedger.BACKPACK_CAPACITY):
		if not ledger.get_backpack_item_at_slot(holder_id, s).is_empty():
			continue
		var cr: Dictionary = ledger.create_item({
			"kind": "prop",
			"title": "占位小物_%d" % s,
			"block_id": "prop_book_stack",
			"owner_scope": "private",
			"owner_id": holder_id,
			"location": {"kind": "backpack", "holder_id": holder_id, "slot_idx": s},
			"state": {},
		})
		_check(bool(cr.get("ok", false)), "filler item created in slot %d" % s)


func _run() -> void:
	_test_species_catalog_and_palette()
	_test_procedural_fish_generator()
	_test_fish_encyclopedia_and_protection()
	_test_fishing_state_machine_and_handoff()
	_test_real_creel_8_capacity_and_full_backpack_guard()
	_test_stocked_pond_fish_and_export_import()
	print("FISHING_CHECK %d checks, %d failures" % [checks, failures])
	quit(1 if failures > 0 else 0)


func _test_species_catalog_and_palette() -> void:
	var gen = FishGen.new(true)
	var sp_list: Array[Dictionary] = gen.list_species()
	_check(sp_list.size() >= 10, "fish_species.json defines >= 10 species (%d)" % sp_list.size())

	var pal_txt: String = FileAccess.get_file_as_string("res://assets/palette/palette_lookup.json")
	var pal_parsed: Variant = JSON.parse_string(pal_txt)
	var valid_ramps: Dictionary = (pal_parsed as Dictionary).get("ramps", {}) if pal_parsed is Dictionary else {}
	var raw_json: String = FileAccess.get_file_as_string("res://assets/gameplay/fish_species.json")
	_check(not ("#000000" in raw_json.to_lower()), "fish_species.json has zero #000000")

	var all_ramps_ok: bool = true
	var all_bounds_ok: bool = true
	for sp in sp_list:
		var pr: String = String(sp.get("palette_ramp", ""))
		var ar: String = String(sp.get("accent_ramp", ""))
		if not valid_ramps.has(pr) or not valid_ramps.has(ar):
			all_ramps_ok = false
		var mn: int = int(sp.get("min_mm", 0))
		var cm: int = int(sp.get("common_mm", 0))
		var mx: int = int(sp.get("max_mm", 0))
		if not (mn > 0 and mn < cm and cm < mx):
			all_bounds_ok = false
	_check(all_ramps_ok, "all fish species palette_ramp & accent_ramp exist in palette_lookup.json")
	_check(all_bounds_ok, "all fish species satisfy 0 < min_mm < common_mm < max_mm")


func _test_procedural_fish_generator() -> void:
	var gen = FishGen.new(true)
	var f1: Dictionary = gen.generate_fish("goldspot_carp", 424242, false)
	var f2: Dictionary = gen.generate_fish("goldspot_carp", 424242, false)
	_check(not f1.is_empty(), "generate_fish produces valid specimen")
	_check(int(f1["length_mm"]) == int(f2["length_mm"]), "deterministic length_mm for same (species_id, seed)")
	_check(String(f1["pattern_variant"]) == String(f2["pattern_variant"]), "deterministic pattern_variant for same seed")
	_check(float(f1["body_scale_ratio"]) == float(f2["body_scale_ratio"]), "deterministic body_scale_ratio")
	_check(float(f1["fin_scale_ratio"]) == float(f2["fin_scale_ratio"]), "deterministic fin_scale_ratio")
	_check(int(f1["sell_price"]) == int(f2["sell_price"]), "deterministic sell_price")

	var item_spec: Dictionary = gen.build_fish_item_spec(f1, "clover", "clover", "res://starter_world/01_starter_island.json", 3, 1700000100)
	var reloaded_spec: Dictionary = gen.reconstruct_from_state(item_spec["state"] as Dictionary)
	_check(int(reloaded_spec["length_mm"]) == int(f1["length_mm"]), "reconstruct_from_state preserves exact length_mm")
	_check(String(reloaded_spec["pattern_variant"]) == String(f1["pattern_variant"]), "reconstruct_from_state preserves exact pattern_variant")
	_check(float(reloaded_spec["body_scale_ratio"]) == float(f1["body_scale_ratio"]), "reconstruct_from_state preserves body_scale_ratio")
	_check(int(reloaded_spec["sell_price"]) == int(f1["sell_price"]), "reconstruct_from_state preserves exact sell_price")

	var sp: Dictionary = gen.get_species("sunny_crucian")
	var min_mm: int = int(sp["min_mm"])
	var common_mm: int = int(sp["common_mm"])
	var max_mm: int = int(sp["max_mm"])
	var mid_count: int = 0
	var extreme_count: int = 0
	var res_rare_vars: int = 0
	var player_rare_vars: int = 0
	var variants_seen: Dictionary = {}
	var sum_len: float = 0.0
	var sample_n: int = 600

	for i in range(sample_n):
		var fs_r: Dictionary = gen.generate_fish("sunny_crucian", 10000 + i * 13, false)
		var l_mm: int = int(fs_r["length_mm"])
		sum_len += float(l_mm)
		if absf(float(l_mm - common_mm)) <= 50.0:
			mid_count += 1
		if l_mm <= min_mm + 20 or l_mm >= max_mm - 20:
			extreme_count += 1
		var v_r: String = String(fs_r["pattern_variant"])
		variants_seen[v_r] = true
		if v_r != "normal":
			res_rare_vars += 1
		var fs_p: Dictionary = gen.generate_fish("sunny_crucian", 10000 + i * 13, true)
		if String(fs_p["pattern_variant"]) != "normal":
			player_rare_vars += 1

	var avg_len: float = sum_len / float(sample_n)
	_check(absf(avg_len - float(common_mm)) < 25.0, "bell distribution mean (%.1fmm) centered near common_mm (%dmm)" % [avg_len, common_mm])
	_check(mid_count > extreme_count * 4, "majority near common_mm (%d) vs rare extremes (%d)" % [mid_count, extreme_count])
	_check(variants_seen.size() >= 4, "pattern variants cover multiple distinct mutations (%d)" % variants_seen.size())
	_check(player_rare_vars > res_rare_vars, "player takeover raises rare variant odds (%d > %d)" % [player_rare_vars, res_rare_vars])

	var ctx_pond: Dictionary = {"terrain": "pond", "weather": "clear", "time": "dusk", "season": "autumn"}
	var w_res: float = gen.compute_species_weight("amber_koi", ctx_pond, false, 0.0)
	var w_plr: float = gen.compute_species_weight("amber_koi", ctx_pond, true, 0.0)
	_check(w_plr > w_res, "player takeover slightly raises rare species weight (%.3f > %.3f)" % [w_plr, w_res])


func _test_fish_encyclopedia_and_protection() -> void:
	var gen = FishGen.new(true)
	var enc = FishEnc.new()
	var ledger = ItemLedger.new()

	var sp1: Dictionary = gen.generate_fish("moonlight_bass", 701, false, "normal")
	sp1["length_mm"] = 350
	var item1_spec: Dictionary = gen.build_fish_item_spec(sp1, "clover", "clover", "res://starter_world/01_starter_island.json", 1, 1700001000)
	item1_spec["item_id"] = "item_fish_01"
	item1_spec["location"] = {"kind": "backpack", "holder_id": "clover", "slot_idx": 0}
	var c1: Dictionary = ledger.create_item(item1_spec)
	_check(bool(c1["ok"]), "create first bass in ledger")
	var r1: Dictionary = enc.record_catch(sp1, "clover", "res://starter_world/01_starter_island.json", "item_fish_01", 1700001000, {}, ledger)
	_check(bool(r1["is_first_catch"]) and bool(r1["is_new_record"]), "first catch triggers is_first_catch & is_new_record")
	_check(bool((ledger.get_item("item_fish_01")["state"] as Dictionary).get("protected", false)), "first catch marks ledger item state.protected = true")
	_check_ledger_valid(ledger, "encyclopedia first catch")

	var sp2: Dictionary = gen.generate_fish("moonlight_bass", 702, false, "normal")
	sp2["length_mm"] = 290
	var item2_spec: Dictionary = gen.build_fish_item_spec(sp2, "mochi", "mochi", "res://starter_world/01_starter_island.json", 1, 1700002000)
	item2_spec["item_id"] = "item_fish_02"
	item2_spec["location"] = {"kind": "backpack", "holder_id": "mochi", "slot_idx": 0}
	ledger.create_item(item2_spec)
	var r2: Dictionary = enc.record_catch(sp2, "mochi", "res://starter_world/01_starter_island.json", "item_fish_02", 1700002000, {}, ledger)
	_check(not bool(r2["is_first_catch"]) and not bool(r2["is_new_record"]) and not bool(r2["is_rare_variant"]), "smaller normal repeat catch is ordinary")
	_check(not bool((ledger.get_item("item_fish_02")["state"] as Dictionary).get("protected", false)), "ordinary repeat fish stays unprotected")

	var sp3: Dictionary = gen.generate_fish("moonlight_bass", 703, true, "normal")
	sp3["length_mm"] = 510
	var item3_spec: Dictionary = gen.build_fish_item_spec(sp3, "mochi", "mochi", "res://starter_world/01_starter_island.json", 2, 1700003000)
	item3_spec["item_id"] = "item_fish_03"
	item3_spec["location"] = {"kind": "backpack", "holder_id": "mochi", "slot_idx": 1}
	ledger.create_item(item3_spec)
	var r3: Dictionary = enc.record_catch(sp3, "mochi", "res://starter_world/01_starter_island.json", "item_fish_03", 1700003000, {}, ledger)
	_check(bool(r3["is_new_record"]) and bool((ledger.get_item("item_fish_03")["state"] as Dictionary).get("protected", false)), "new record fish marked protected in ledger")

	var sp4: Dictionary = gen.generate_fish("moonlight_bass", 704, true, "gold")
	sp4["length_mm"] = 310
	var item4_spec: Dictionary = gen.build_fish_item_spec(sp4, "clover", "clover", "res://starter_world/01_starter_island.json", 2, 1700004000)
	item4_spec["item_id"] = "item_fish_04"
	item4_spec["location"] = {"kind": "backpack", "holder_id": "clover", "slot_idx": 1}
	ledger.create_item(item4_spec)
	var r4: Dictionary = enc.record_catch(sp4, "clover", "res://starter_world/01_starter_island.json", "item_fish_04", 1700004000, {}, ledger)
	_check(bool(r4["is_rare_variant"]) and bool((ledger.get_item("item_fish_04")["state"] as Dictionary).get("protected", false)), "rare variant fish marked protected in ledger")

	var rep_res: Dictionary = enc.set_representative("moonlight_bass", "item_fish_04", sp4, {}, ledger, "clover")
	_check(bool(rep_res["ok"]), "set_representative succeeds")
	var entry: Dictionary = enc.get_entry("moonlight_bass")
	_check(String(entry["representative_item_id"]) == "item_fish_04", "representative_item_id updated")
	_check(String(entry["first_actor_id"]) == "clover" and int(entry["max_length_mm"]) == 510 and int(entry["catch_count"]) == 4, "first_actor_id & max_length_mm preserved independently")
	_check_ledger_valid(ledger, "set_representative")

	# export_state / import_state（含空字典兼容）
	var exported: Dictionary = enc.export_state()
	var enc2 = FishEnc.new()
	enc2.import_state({})
	_check(enc2.list_entries().is_empty(), "encyclopedia import_state({}) clears cleanly")
	enc2.import_state(exported)
	var e2: Dictionary = enc2.get_entry("moonlight_bass")
	_check(int(e2.get("max_length_mm", 0)) == 510 and String(e2.get("representative_item_id", "")) == "item_fish_04", "encyclopedia export/import round-trip exact")


func _test_fishing_state_machine_and_handoff() -> void:
	var gen = FishGen.new(true)
	var enc = FishEnc.new()
	var ledger = ItemLedger.new()
	var fish_act = FishingAct.new(gen)

	# 1. 在账本中创建真实鱼篓容器
	var creel_r: Dictionary = _create_creel_in_ledger(ledger, "item_creel_01", "clover", 0)
	_check(bool(creel_r["ok"]), "real creel container created in ledger")
	_check_ledger_valid(ledger, "creel created")

	# 2. 地形格水岸检查
	var grid: ValleyTerrainGrid = ValleyTerrainGrid.new()
	var spec: Dictionary = grid.create_default_flat_grid()
	grid.cols = int(spec["cols"])
	grid.rows = int(spec["rows"])
	grid.cell_size_m = float(spec["cell_size_m"])
	grid.layer_height_m = float(spec["layer_height_m"])
	grid.origin_x = float((spec["origin"] as Array)[0])
	grid.origin_z = float((spec["origin"] as Array)[1])
	for hv in (spec["heights"] as Array):
		grid.heights.append(int(hv))
	for wv in (spec["waters"] as Array):
		grid.waters.append(int(wv))
	for sv in (spec["surfaces"] as Array):
		grid.surfaces.append(int(sv))
	for chv in (spec["chamfers"] as Array):
		grid.chamfers.append(int(chv))
	var shore_ok: Dictionary = FishingAct.find_shore_for_water(grid, Vector2i(13, 6))
	_check(bool(shore_ok.get("ok", false)) and grid.is_water(13, 6), "find_shore_for_water finds valid shore next to ValleyTerrainGrid water cell")
	var shore_bad: Dictionary = FishingAct.find_shore_for_water(grid, Vector2i(5, 6))
	_check(not bool(shore_bad.get("ok", false)), "find_shore_for_water rejects dry land cell")
	grid.free()

	# 3. 完整状态机 + 真实鱼篓落袋
	var st_r: Dictionary = fish_act.start_cast({
		"actor_id": "clover",
		"water_cell": Vector2i(13, 6),
		"shore_pos": Vector3(7.0, 0.0, -1.0),
		"wait_sec": 0.5,
		"nibble_sec": 0.25,
		"nibbles_target": 2,
		"creel_item_id": "item_creel_01",
		"seed": 5001,
	}, null, ledger)
	_check(bool(st_r["ok"]), "start_cast with real creel succeeds")
	var cid: String = String(st_r["cast_id"])
	_check(String(fish_act.get_cast(cid)["phase"]) == "walking_to_shore", "starts in walking_to_shore")

	fish_act.arrive_at_shore(cid)
	var to_r: Dictionary = fish_act.take_over_cast(cid)
	_check(bool(to_r["ok"]) and String(fish_act.get_cast(cid)["controller"]) == "player", "take_over_cast switches controller to player")

	fish_act.tick(0.65, enc, ledger)
	fish_act.tick(0.55, enc, ledger)
	fish_act.tick(0.28, enc, ledger)
	fish_act.tick(0.28, enc, ledger)
	_check(String(fish_act.get_cast(cid)["phase"]) == "biting", "nibbling -> biting")

	# 0.9s + 0.3s 宽限窗内提竿
	fish_act.tick(1.08, enc, ledger)
	var grace_reel: Dictionary = fish_act.player_reel(cid)
	_check(bool(grace_reel["ok"]) and bool(grace_reel.get("within_grace", false)), "player_reel succeeds inside 0.3s grace window")

	fish_act.tick(2.0, enc, ledger)
	_check(String(fish_act.get_cast(cid)["phase"]) == "landed", "reeling -> landed")
	_check(ledger.get_container_children("item_creel_01").size() == 1, "first catch placed into real creel container in ledger")
	_check_ledger_valid(ledger, "first catch into creel")

	# 错过窗口跑鱼回到 waiting（同一 cast_id）
	fish_act.tick(0.7, enc, ledger)
	fish_act.tick(0.55, enc, ledger)
	fish_act.tick(0.28, enc, ledger)
	fish_act.tick(0.28, enc, ledger)
	fish_act.tick(1.30, enc, ledger)
	_check(String(fish_act.get_cast(cid)["phase"]) == "escaped", "missing 0.9s+0.3s window causes fish escape")
	fish_act.tick(0.55, enc, ledger)
	_check(String(fish_act.get_cast(cid)["phase"]) == "waiting", "escaped returns to waiting on same cast_id")

	# 窗口失焦后居民无缝接回同一 cast_id 并完成收鱼
	fish_act.tick(0.55, enc, ledger)
	fish_act.tick(0.28, enc, ledger)
	var resumed_ids: Array[String] = fish_act.notify_window_blur()
	_check(resumed_ids.has(cid) and String(fish_act.get_cast(cid)["controller"]) == "resident", "notify_window_blur seamlessly returns cast to resident")
	fish_act.tick(0.30, enc, ledger)
	fish_act.tick(0.50, enc, ledger)
	fish_act.tick(2.0, enc, ledger)
	_check(ledger.get_container_children("item_creel_01").size() == 2, "resident catch stored into real creel (2 fish)")
	_check_ledger_valid(ledger, "resident catch into creel")


func _test_real_creel_8_capacity_and_full_backpack_guard() -> void:
	var gen = FishGen.new(true)
	var enc = FishEnc.new()
	var ledger = ItemLedger.new()
	var fish_act = FishingAct.new(gen)

	# 1. 不存在的假鱼篓 ID 必须被严格拒绝！
	var fake_creel_r: Dictionary = fish_act.start_cast({
		"actor_id": "clover",
		"water_cell": Vector2i(3, 3),
		"creel_item_id": "nonexistent_creel",
	}, null, ledger)
	_check(not bool(fake_creel_r["ok"]) and String(fake_creel_r["reason"]) == "creel_not_found", "nonexistent creel container rejected cleanly")

	# 2. 真实 8 格鱼篓：即使背包其余 19 格全满，仍可钓满 8 条入鱼篓，第 9 竿被真实容量上限拒绝！
	_create_creel_in_ledger(ledger, "item_creel_real8", "clover", 0)
	_fill_backpack(ledger, "clover")
	_check_ledger_valid(ledger, "backpack filled with creel in slot 0")

	var st_r: Dictionary = fish_act.start_cast({
		"actor_id": "clover",
		"water_cell": Vector2i(3, 3),
		"already_at_shore": true,
		"wait_sec": 0.25,
		"nibble_sec": 0.15,
		"nibbles_target": 1,
		"creel_item_id": "item_creel_real8",
		"creel_capacity": 99, # 刻意传超大值，验证必须强制截断为统一 8 格
		"seed": 9101,
	}, null, ledger)
	_check(bool(st_r["ok"]) and int((st_r["cast"] as Dictionary)["creel_capacity"]) == FishingAct.CREEL_CAPACITY, "creel capacity enforced strictly at 8")
	var cid: String = String(st_r["cast_id"])
	for _step in range(160):
		fish_act.tick(0.35, enc, ledger)
		if String(fish_act.get_cast(cid)["phase"]) == "ended":
			break
	var final_c: Dictionary = fish_act.get_cast(cid)
	_check(String(final_c["phase"]) == "ended" and String(final_c["end_reason"]) == "creel_full", "fishing ends cleanly when real 8-slot creel is full")
	_check(ledger.get_container_children("item_creel_real8").size() == 8, "real creel container holds exact 8 fish items")
	_check_ledger_valid(ledger, "after filling real 8-slot creel")

	# 刻意传入虚假的 creel_count = 0，必须以账本实查的 8 条为准拒绝开竿！
	var lie_reject: Dictionary = fish_act.start_cast({
		"actor_id": "clover",
		"water_cell": Vector2i(3, 3),
		"creel_item_id": "item_creel_real8",
		"creel_count": 0,
	}, null, ledger)
	_check(not bool(lie_reject["ok"]) and String(lie_reject["reason"]) == "creel_full", "ignores spoofed creel_count=0 and rejects full real creel")

	# 3. 无鱼篓满包防丢鱼测试：开竿前置拦截 + 收竿前中途塞满背包不丢鱼不写假图鉴！
	var ledger_bp = ItemLedger.new()
	var enc_bp = FishEnc.new()
	var fa_bp = FishingAct.new(gen)
	_fill_backpack(ledger_bp, "mochi")
	var bp_start_reject: Dictionary = fa_bp.start_cast({
		"actor_id": "mochi",
		"water_cell": Vector2i(3, 3),
		"already_at_shore": true,
	}, null, ledger_bp)
	_check(not bool(bp_start_reject["ok"]) and String(bp_start_reject["reason"]) == "backpack_full", "start_cast rejects full backpack without creel")

	# 先空 1 格开竿，起竿前把最后 1 格塞满 -> 必须干净中止且图鉴零新增！
	var last_slot_item: Dictionary = ledger_bp.get_backpack_item_at_slot("mochi", 19)
	ledger_bp.consume_item(String(last_slot_item["item_id"]), "mochi")
	var mid_cast_r: Dictionary = fa_bp.start_cast({
		"actor_id": "mochi",
		"water_cell": Vector2i(3, 3),
		"already_at_shore": true,
		"wait_sec": 0.25,
		"nibble_sec": 0.15,
		"nibbles_target": 1,
		"seed": 7777,
	}, null, ledger_bp)
	_check(bool(mid_cast_r["ok"]), "cast starts with 1 free backpack slot")
	var mid_cid: String = String(mid_cast_r["cast_id"])
	fa_bp.tick(0.65, enc_bp, ledger_bp) # -> waiting
	fa_bp.tick(0.30, enc_bp, ledger_bp) # -> nibbling
	fa_bp.tick(0.20, enc_bp, ledger_bp) # -> biting
	fa_bp.tick(0.50, enc_bp, ledger_bp) # -> reeling
	_check(String(fa_bp.get_cast(mid_cid)["phase"]) == "reeling", "cast reaches reeling phase")

	# 中途填满最后一格背包
	ledger_bp.create_item({
		"kind": "prop",
		"title": "中途塞满",
		"block_id": "prop_book_stack",
		"owner_scope": "private",
		"owner_id": "mochi",
		"location": {"kind": "backpack", "holder_id": "mochi", "slot_idx": 19},
		"state": {},
	})
	fa_bp.tick(2.0, enc_bp, ledger_bp)
	var blocked_c: Dictionary = fa_bp.get_cast(mid_cid)
	_check(String(blocked_c["phase"]) == "ended" and String(blocked_c["end_reason"]) == "backpack_full", "mid-reel full backpack ends cast cleanly with backpack_full")
	_check(enc_bp.list_entries().is_empty(), "blocked catch writes ZERO phantom encyclopedia entries")
	_check_ledger_valid(ledger_bp, "after mid-reel full backpack abort")


func _test_stocked_pond_fish_and_export_import() -> void:
	var gen = FishGen.new(true)
	var fish_act = FishingAct.new(gen)

	var koi_spec: Dictionary = gen.generate_fish("amber_koi", 8801, false, "gold")
	var medaka_spec: Dictionary = gen.generate_fish("jade_medaka", 8802, false, "normal")
	var sc_path: String = "res://starter_world/01_starter_island.json"

	var sk1: Dictionary = fish_act.stock_fish("item_koi_01", "clover", sc_path, Vector2i(2, 2), koi_spec)
	var sk2: Dictionary = fish_act.stock_fish("item_medaka_02", "clover", sc_path, Vector2i(4, 2), medaka_spec)
	_check(bool(sk1["ok"]) and bool(sk2["ok"]), "stock_fish places two owned fish in pond")
	_check(not fish_act.can_rod_catch_item("item_koi_01"), "stocked pond fish cannot be caught by fishing rod")
	_check(not bool(fish_act.scoop_stocked_fish("item_koi_01", "mochi")["ok"]), "other resident cannot scoop clover's stocked fish")

	var pond_orig: Array = [Vector2i(2, 2), Vector2i(3, 2), Vector2i(4, 2)]
	var snap_before_edit: Dictionary = fish_act.capture_stocked_snapshot(sc_path)

	var pond_split: Array = [Vector2i(2, 2), Vector2i(4, 2)]
	var split_res: Dictionary = fish_act.reconcile_stocked_fish_with_terrain(sc_path, pond_split, pond_orig)
	_check((split_res["stayed"] as Array).size() == 2, "splitting pond keeps each stocked fish on its own side")

	fish_act.restore_stocked_snapshot(snap_before_edit)
	var pond_shrink: Array = [Vector2i(3, 2), Vector2i(4, 2)]
	var shrink_res: Dictionary = fish_act.reconcile_stocked_fish_with_terrain(sc_path, pond_shrink, pond_orig)
	_check((shrink_res["relocated"] as Array).size() == 1 and fish_act.stocked_fish["item_koi_01"]["water_cell"] == Vector2i(3, 2), "shrinking pond migrates displaced stocked fish cleanly")

	var fill_res: Dictionary = fish_act.reconcile_stocked_fish_with_terrain(sc_path, [], pond_shrink)
	_check((fill_res["recalled"] as Array).size() == 2 and fish_act.get_recalled_stocked_for_owner("clover").size() == 2, "filling pond recalls stocked fish to owner storage")

	var undo_res: Dictionary = fish_act.restore_stocked_snapshot(snap_before_edit)
	_check(bool(undo_res["ok"]) and int(undo_res["restored_in_water"]) == 2 and fish_act.get_recalled_stocked_for_owner("clover").is_empty(), "undo terrain edit restores original cells with zero duplicates")

	# export_state / import_state（含空字典兼容）
	var exported: Dictionary = fish_act.export_state()
	var fish_act2 = FishingAct.new(gen)
	fish_act2.import_state({})
	_check(fish_act2.stocked_fish.is_empty(), "fishing import_state({}) clears cleanly")
	fish_act2.import_state(exported)
	_check(fish_act2.stocked_fish.size() == 2 and fish_act2.stocked_fish["item_koi_01"]["water_cell"] == Vector2i(2, 2), "fishing export/import round-trip exact")

	var scoop_ok: Dictionary = fish_act.scoop_stocked_fish("item_koi_01", "clover")
	_check(bool(scoop_ok["ok"]) and not fish_act.is_stocked_fish("item_koi_01"), "owner can explicitly scoop stocked fish back")
