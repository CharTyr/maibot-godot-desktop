extends SceneTree
## Mai Valley · 钓鱼系统、程序化鱼类、共享图鉴与放养鱼塘无头回归检查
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


func _run() -> void:
	_test_species_catalog_and_palette()
	_test_procedural_fish_generator()
	_test_fish_encyclopedia_and_protection()
	_test_fishing_state_machine_and_handoff()
	_test_creel_capacity_and_stocked_pond_fish()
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

	# 保存至物品 state 后模拟读档/转交重构，必须与原个体分毫不差
	var item_spec: Dictionary = gen.build_fish_item_spec(f1, "clover", "clover", "res://starter_world/01_starter_island.json", 3, 1700000100)
	var reloaded_spec: Dictionary = gen.reconstruct_from_state(item_spec["state"] as Dictionary)
	_check(int(reloaded_spec["length_mm"]) == int(f1["length_mm"]), "reconstruct_from_state preserves exact length_mm")
	_check(String(reloaded_spec["pattern_variant"]) == String(f1["pattern_variant"]), "reconstruct_from_state preserves exact pattern_variant")
	_check(float(reloaded_spec["body_scale_ratio"]) == float(f1["body_scale_ratio"]), "reconstruct_from_state preserves body_scale_ratio")
	_check(int(reloaded_spec["sell_price"]) == int(f1["sell_price"]), "reconstruct_from_state preserves exact sell_price")

	# 钟形体长分布 + 变异独立性统计验证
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

	# 玩家接管提升稀有鱼种权重
	var ctx_pond: Dictionary = {"terrain": "pond", "weather": "clear", "time": "dusk", "season": "autumn"}
	var w_res: float = gen.compute_species_weight("amber_koi", ctx_pond, false, 0.0)
	var w_plr: float = gen.compute_species_weight("amber_koi", ctx_pond, true, 0.0)
	_check(w_plr > w_res, "player takeover slightly raises rare species weight (%.3f > %.3f)" % [w_plr, w_res])


func _test_fish_encyclopedia_and_protection() -> void:
	var gen = FishGen.new(true)
	var enc = FishEnc.new()

	# 1. 首次钓获 -> 自动保护 + 设为默认代表鱼 + 记录最大体长
	var sp1: Dictionary = gen.generate_fish("moonlight_bass", 701, false, "normal")
	sp1["length_mm"] = 350
	var item1: Dictionary = gen.build_fish_item_spec(sp1, "clover", "clover", "res://starter_world/01_starter_island.json", 1, 1700001000)
	item1["item_id"] = "item_fish_01"
	var r1: Dictionary = enc.record_catch(sp1, "clover", "res://starter_world/01_starter_island.json", "item_fish_01", 1700001000, item1)
	_check(bool(r1["is_first_catch"]) and bool(r1["is_new_record"]), "first catch triggers is_first_catch & is_new_record")
	_check(bool((item1["state"] as Dictionary).get("protected", false)), "first catch marks item state.protected = true")

	# 2. 第二条较小普通鱼 -> 不保护，catch_count == 2
	var sp2: Dictionary = gen.generate_fish("moonlight_bass", 702, false, "normal")
	sp2["length_mm"] = 290
	var item2: Dictionary = gen.build_fish_item_spec(sp2, "mochi", "mochi", "res://starter_world/01_starter_island.json", 1, 1700002000)
	item2["item_id"] = "item_fish_02"
	var r2: Dictionary = enc.record_catch(sp2, "mochi", "res://starter_world/01_starter_island.json", "item_fish_02", 1700002000, item2)
	_check(not bool(r2["is_first_catch"]) and not bool(r2["is_new_record"]) and not bool(r2["is_rare_variant"]), "smaller normal repeat catch is ordinary")
	_check(not bool((item2["state"] as Dictionary).get("protected", false)), "ordinary repeat fish stays unprotected (cookable)")

	# 3. 创纪录大鱼 -> 自动保护 + 更新 max_length_mm，同时保留首次钓获与原代表鱼
	var sp3: Dictionary = gen.generate_fish("moonlight_bass", 703, true, "normal")
	sp3["length_mm"] = 510
	var item3: Dictionary = gen.build_fish_item_spec(sp3, "mochi", "mochi", "res://starter_world/01_starter_island.json", 2, 1700003000)
	item3["item_id"] = "item_fish_03"
	var r3: Dictionary = enc.record_catch(sp3, "mochi", "res://starter_world/01_starter_island.json", "item_fish_03", 1700003000, item3)
	_check(bool(r3["is_new_record"]) and not bool(r3["is_first_catch"]), "larger catch sets is_new_record")
	_check(bool((item3["state"] as Dictionary).get("protected", false)), "new record fish marked state.protected = true")

	# 4. 罕见变异小鱼 -> 自动保护
	var sp4: Dictionary = gen.generate_fish("moonlight_bass", 704, true, "gold")
	sp4["length_mm"] = 310
	var item4: Dictionary = gen.build_fish_item_spec(sp4, "clover", "clover", "res://starter_world/01_starter_island.json", 2, 1700004000)
	item4["item_id"] = "item_fish_04"
	var r4: Dictionary = enc.record_catch(sp4, "clover", "res://starter_world/01_starter_island.json", "item_fish_04", 1700004000, item4)
	_check(bool(r4["is_rare_variant"]) and bool((item4["state"] as Dictionary).get("protected", false)), "rare variant fish marked state.protected = true")

	# 5. 更换代表鱼为金色变异个体，绝不覆盖首次钓获者与 510mm 最大纪录！
	var rep_res: Dictionary = enc.set_representative("moonlight_bass", "item_fish_04", sp4, item4)
	_check(bool(rep_res["ok"]), "set_representative succeeds")
	var entry: Dictionary = enc.get_entry("moonlight_bass")
	_check(String(entry["representative_item_id"]) == "item_fish_04", "representative_item_id updated to item_fish_04")
	_check(String(entry["first_actor_id"]) == "clover", "first_actor_id preserved as clover")
	_check(int(entry["max_length_mm"]) == 510, "max_length_mm preserved independently as 510")
	_check(int(entry["catch_count"]) == 4, "catch_count accurately tracks 4")

	# 6. export_state / import_state 完整往返
	var exported: Dictionary = enc.export_state()
	var enc2 = FishEnc.new()
	enc2.import_state(exported)
	var e2: Dictionary = enc2.get_entry("moonlight_bass")
	_check(int(e2.get("max_length_mm", 0)) == 510 and String(e2.get("representative_item_id", "")) == "item_fish_04", "encyclopedia export/import round-trip exact")


func _test_fishing_state_machine_and_handoff() -> void:
	var gen = FishGen.new(true)
	var enc = FishEnc.new()
	var ledger = ItemLedger.new()
	var fish_act = FishingAct.new(gen)

	# 1. 地形格水岸检查（直接验证与 ValleyTerrainGrid 契约一致的 is_water / cell_center_world）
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

	# 2. 完整状态机：walking_to_shore -> casting -> waiting -> nibbling -> biting
	var st_r: Dictionary = fish_act.start_cast({
		"actor_id": "clover",
		"water_cell": Vector2i(13, 6),
		"shore_pos": Vector3(7.0, 0.0, -1.0),
		"wait_sec": 0.5,
		"nibble_sec": 0.25,
		"nibbles_target": 2,
		"creel_item_id": "item_creel_01",
		"creel_capacity": 4,
		"seed": 5001,
	})
	_check(bool(st_r["ok"]), "start_cast succeeds")
	var cid: String = String(st_r["cast_id"])
	_check(String(fish_act.get_cast(cid)["phase"]) == "walking_to_shore", "starts in walking_to_shore")

	fish_act.arrive_at_shore(cid)
	_check(String(fish_act.get_cast(cid)["phase"]) == "casting", "arrive_at_shore -> casting")

	# 玩家接管同一 cast_id
	var to_r: Dictionary = fish_act.take_over_cast(cid)
	_check(bool(to_r["ok"]) and String(fish_act.get_cast(cid)["controller"]) == "player", "take_over_cast switches controller to player")

	fish_act.tick(0.65, enc, ledger)
	_check(String(fish_act.get_cast(cid)["phase"]) == "waiting", "casting -> waiting")
	fish_act.tick(0.55, enc, ledger)
	_check(String(fish_act.get_cast(cid)["phase"]) == "nibbling", "waiting -> nibbling")
	fish_act.tick(0.28, enc, ledger)
	fish_act.tick(0.28, enc, ledger)
	_check(String(fish_act.get_cast(cid)["phase"]) == "biting", "nibbling -> biting")

	# 3. 咬钩宽限窗测试：0.9s + 0.3s 宽限内（1.08s）提竿依然成功上钩！
	fish_act.tick(1.08, enc, ledger)
	_check(String(fish_act.get_cast(cid)["phase"]) == "biting", "still biting inside 0.9s + 0.3s grace window (1.08s)")
	var grace_reel: Dictionary = fish_act.player_reel(cid)
	_check(bool(grace_reel["ok"]) and bool(grace_reel.get("within_grace", false)), "player_reel succeeds inside 0.3s grace window")
	_check(String(fish_act.get_cast(cid)["phase"]) == "reeling", "hooked -> reeling")

	# 完成收竿落袋
	fish_act.tick(2.0, enc, ledger)
	var after_land: Dictionary = fish_act.get_cast(cid)
	_check(String(after_land["phase"]) == "landed", "reeling -> landed")
	_check((after_land["catches"] as Array).size() == 1, "first catch landed cleanly")

	# 4. 回到 waiting 后，测试错过 1.2s 窗口跑鱼 -> escaped -> 回到 waiting（同一 cast_id！）
	fish_act.tick(0.7, enc, ledger)
	_check(String(fish_act.get_cast(cid)["phase"]) == "waiting", "landed -> waiting for next bite on same cast_id")
	fish_act.tick(0.55, enc, ledger)
	fish_act.tick(0.28, enc, ledger)
	fish_act.tick(0.28, enc, ledger)
	_check(String(fish_act.get_cast(cid)["phase"]) == "biting", "second bite started")
	fish_act.tick(1.30, enc, ledger)
	_check(String(fish_act.get_cast(cid)["phase"]) == "escaped", "missing 0.9s+0.3s window causes fish escape")
	fish_act.tick(0.55, enc, ledger)
	_check(String(fish_act.get_cast(cid)["phase"]) == "waiting", "escaped returns to waiting on same cast_id")
	_check((fish_act.get_cast(cid)["catches"] as Array).size() == 1, "escape never loses previously landed fish")

	# 5. 切出窗口（blur）后居民无缝接回同一 cast_id 并自主完成钓获！
	fish_act.tick(0.55, enc, ledger)
	fish_act.tick(0.28, enc, ledger)
	var resumed_ids: Array[String] = fish_act.notify_window_blur()
	_check(resumed_ids.has(cid), "notify_window_blur hands cast back to resident")
	_check(String(fish_act.get_cast(cid)["controller"]) == "resident", "controller smoothly reverted to resident")
	_check(String(fish_act.get_cast(cid)["cast_id"]) == cid, "exact same cast_id preserved across handoff")
	fish_act.tick(0.30, enc, ledger) # -> biting
	fish_act.tick(0.50, enc, ledger) # resident reacts -> reeling
	fish_act.tick(2.0, enc, ledger)  # -> landed
	_check((fish_act.get_cast(cid)["catches"] as Array).size() == 2, "resident seamlessly finishes catch on resumed cast_id")


func _test_creel_capacity_and_stocked_pond_fish() -> void:
	var gen = FishGen.new(true)
	var enc = FishEnc.new()
	var ledger = ItemLedger.new()
	var fish_act = FishingAct.new(gen)

	# 1. 鱼篓容量 = 2，钓满后自然结束，且装满时禁止再次开钓
	var st_r: Dictionary = fish_act.start_cast({
		"actor_id": "clover",
		"water_cell": Vector2i(3, 3),
		"already_at_shore": true,
		"wait_sec": 0.25,
		"nibble_sec": 0.15,
		"nibbles_target": 1,
		"creel_item_id": "item_creel_small",
		"creel_capacity": 2,
		"seed": 9101,
	})
	var cid: String = String(st_r["cast_id"])
	for _step in range(30):
		fish_act.tick(0.35, enc, ledger)
		if String(fish_act.get_cast(cid)["phase"]) == "ended":
			break
	var final_c: Dictionary = fish_act.get_cast(cid)
	_check(String(final_c["phase"]) == "ended" and String(final_c["end_reason"]) == "creel_full", "fishing ends cleanly when creel reaches capacity")
	_check((final_c["catches"] as Array).size() == 2, "creel holds exact 2 catches")

	var full_reject: Dictionary = fish_act.start_cast({
		"actor_id": "clover",
		"water_cell": Vector2i(3, 3),
		"creel_item_id": "item_creel_small",
		"creel_capacity": 2,
		"creel_count": 2,
	})
	_check(not bool(full_reject["ok"]) and String(full_reject["reason"]) == "creel_full", "refuses new cast when creel is already full")

	# 2. 放养鱼（stocked_fish）：绝不被鱼竿钓起 + 地形缩小迁移 + 分割留原侧 + 填平收回 + 撤销无损恢复
	var koi_spec: Dictionary = gen.generate_fish("amber_koi", 8801, false, "gold")
	var medaka_spec: Dictionary = gen.generate_fish("jade_medaka", 8802, false, "normal")
	var sc_path: String = "res://starter_world/01_starter_island.json"

	var sk1: Dictionary = fish_act.stock_fish("item_koi_01", "clover", sc_path, Vector2i(2, 2), koi_spec)
	var sk2: Dictionary = fish_act.stock_fish("item_medaka_02", "clover", sc_path, Vector2i(4, 2), medaka_spec)
	_check(bool(sk1["ok"]) and bool(sk2["ok"]), "stock_fish places two owned fish in pond")
	_check(not fish_act.can_rod_catch_item("item_koi_01"), "stocked pond fish cannot be caught by fishing rod")
	_check(not bool(fish_act.scoop_stocked_fish("item_koi_01", "mochi")["ok"]), "other resident cannot scoop clover's stocked fish")

	# 原始 3 格连续池塘: (2,2), (3,2), (4,2)
	var pond_orig: Array = [Vector2i(2, 2), Vector2i(3, 2), Vector2i(4, 2)]
	var snap_before_edit: Dictionary = fish_act.capture_stocked_snapshot(sc_path)

	# 分割池塘：填掉中间格 (3,2) -> (2,2) 与 (4,2) 仍各自留在所在一侧
	var pond_split: Array = [Vector2i(2, 2), Vector2i(4, 2)]
	var split_res: Dictionary = fish_act.reconcile_stocked_fish_with_terrain(sc_path, pond_split, pond_orig)
	_check((split_res["stayed"] as Array).size() == 2, "splitting pond keeps each stocked fish on its own side")

	# 缩小池塘：填掉左侧 (2,2)，但保留 (3,2) 与 (4,2) -> koi_01 迁往邻近剩余水面 (3,2)
	fish_act.restore_stocked_snapshot(snap_before_edit)
	var pond_shrink: Array = [Vector2i(3, 2), Vector2i(4, 2)]
	var shrink_res: Dictionary = fish_act.reconcile_stocked_fish_with_terrain(sc_path, pond_shrink, pond_orig)
	_check((shrink_res["relocated"] as Array).size() == 1, "shrinking pond migrates displaced stocked fish to remaining water")
	_check(fish_act.stocked_fish["item_koi_01"]["water_cell"] == Vector2i(3, 2), "displaced koi migrated cleanly to (3,2)")

	# 填平整个池塘：收回原主人储物空间，绝不丢失
	var fill_res: Dictionary = fish_act.reconcile_stocked_fish_with_terrain(sc_path, [], pond_shrink)
	_check((fill_res["recalled"] as Array).size() == 2, "filling pond completely recalls both stocked fish to owner storage")
	_check(fish_act.get_stocked_fish_in_scene(sc_path).is_empty(), "zero stocked fish left in filled pond")
	_check(fish_act.get_recalled_stocked_for_owner("clover").size() == 2, "both recalled fish safely stored for owner clover")

	# 撤销地形改造：无损恢复原始位置，无丢失、无重复！
	var undo_res: Dictionary = fish_act.restore_stocked_snapshot(snap_before_edit)
	_check(bool(undo_res["ok"]) and int(undo_res["restored_in_water"]) == 2, "undo terrain edit restores both stocked fish to water")
	_check(fish_act.get_recalled_stocked_for_owner("clover").is_empty(), "undo clears recalled storage copies (zero duplicates)")
	_check(fish_act.stocked_fish["item_koi_01"]["water_cell"] == Vector2i(2, 2), "koi_01 restored to exact original cell (2,2)")
	_check(fish_act.stocked_fish["item_medaka_02"]["water_cell"] == Vector2i(4, 2), "medaka_02 restored to exact original cell (4,2)")

	# 主动捞回成功
	var scoop_ok: Dictionary = fish_act.scoop_stocked_fish("item_koi_01", "clover")
	_check(bool(scoop_ok["ok"]) and not fish_act.is_stocked_fish("item_koi_01"), "owner can explicitly scoop stocked fish back")
