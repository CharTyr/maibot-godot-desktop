extends SceneTree
## Mai Valley v3 · 阶段一世界存档持久化模块自检测试
## 用法:
##   godot --headless --audio-driver Dummy --path godot -s tools/world_store_check.gd

const WorldStore := preload("res://scripts/valley_world_store.gd")

var checks: int = 0
var failures: int = 0
var test_root: String = ""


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
	var run_id: String = "%d_%d" % [OS.get_process_id(), Time.get_ticks_usec()]
	test_root = "user://_world_store_check_" + run_id

	_test_defaults_and_paths()
	_test_first_run_empty_slot()
	_test_round_trip_and_backup_rotation()
	_test_corruption_recovery_and_backup_protection()
	_test_future_and_invalid_versions()
	_test_write_failures_and_invalid_inputs()
	_test_v2_format_v1_compat_and_strict_schema()

	_cleanup_dir_recursive(test_root)
	var root_abs: String = ProjectSettings.globalize_path(test_root)
	_check(not DirAccess.dir_exists_absolute(root_abs), "cleanup removed isolated test directory")

	print("WORLD_STORE_CHECK %d checks, %d failures" % [checks, failures])
	quit(1 if failures > 0 else 0)


func _make_sample_world_v1() -> Dictionary:
	return {
		"active_scene": "res://scenes_data/01_outdoor_village.json",
		"solar_hour": 10.75,
		"scenes": {
			"res://scenes_data/01_outdoor_village.json": {
				"type": "outdoor",
				"biome": "summer_meadow",
				"weather": "clear_pollen",
				"blocks": [
					{
						"inst_uid": "bench_01",
						"id": "bench_wood",
						"pos": [2.25, 0.0, -1.5],
						"rot_y": 90.0,
						"state": {"occupied": true, "occupant_id": "clover", "occupant_ids": ["clover"]},
					},
				],
				"residents_ref": [
					{
						"char_id": "clover",
						"pos": [2.25, 0.0, -1.5],
						"sprite": "clover_sit.png",
						"seat_uid": "bench_01:0",
					},
				],
				"meta_note": "MaiValley · 首日快照",
				"nullable_field": null,
			},
		},
		"residents": {
			"clover": {
				"scene_path": "res://scenes_data/01_outdoor_village.json",
				"transferred": true,
				"ref": {
					"char_id": "clover",
					"pos": [2.25, 0.0, -1.5],
					"sprite": "clover_sit.png",
					"seat_uid": "bench_01:0",
				},
			},
		},
		"settlements": {
			"sunny_valley": {
				"name": "MaiValley 聚落",
				"tier": 2,
				"prosperity": 87.375,
				"unlocked": true,
				"tags": ["plaza", "bakery"],
			},
		},
	}


func _make_sample_world_v2() -> Dictionary:
	return {
		"active_scene": "res://scenes_data/02_indoor_parlor_kitchen.json",
		"solar_hour": 18.125,
		"scenes": {
			"res://scenes_data/01_outdoor_village.json": {
				"type": "outdoor",
				"blocks": [],
				"residents_ref": [],
			},
			"res://scenes_data/02_indoor_parlor_kitchen.json": {
				"type": "indoor",
				"blocks": [{"inst_uid": "lamp_01", "pos": [0.5, 0.0, 0.25], "on": true}],
				"residents_ref": [{"char_id": "clover", "pos": [1.0, 0.0, 0.5], "sprite": "clover_front.png"}],
			},
		},
		"residents": {
			"clover": {
				"scene_path": "res://scenes_data/02_indoor_parlor_kitchen.json",
				"transferred": true,
			},
			"asya": {
				"scene_path": "res://scenes_data/02_indoor_parlor_kitchen.json",
				"transferred": false,
			},
		},
		"settlements": {
			"sunny_valley": {
				"name": "MaiValley 聚落",
				"tier": 3,
				"prosperity": 112.625,
				"unlocked": true,
			},
		},
	}


func _make_sample_world_v3() -> Dictionary:
	return {
		"active_scene": "res://scenes_data/07_outdoor_acnh_waterfall_valley.json",
		"solar_hour": 21.5,
		"scenes": {
			"res://scenes_data/07_outdoor_acnh_waterfall_valley.json": {
				"type": "outdoor",
				"blocks": [],
				"residents_ref": [],
			},
		},
		"residents": {},
		"settlements": {"waterfall": {"bridges": 2}},
	}


func _test_defaults_and_paths() -> void:
	var def_store: RefCounted = WorldStore.new()
	_check(def_store.get_base_dir() == "user://worlds/default", "default base_dir is user://worlds/default")
	_check(def_store.get_save_path() == "user://worlds/default/world.json", "default save path is user://worlds/default/world.json")

	var norm_store: RefCounted = WorldStore.new(test_root + "/norm_slot///")
	_check(norm_store.get_base_dir() == test_root + "/norm_slot", "trailing slashes normalized in base_dir")

	var bad_store: RefCounted = WorldStore.new("")
	var bad_load: Dictionary = bad_store.load_world()
	_check(not bool(bad_load.ok) and String(bad_load.reason) == "invalid_base_dir", "empty base_dir load fails cleanly")
	var bad_save: Dictionary = bad_store.save_world(_make_sample_world_v1())
	_check(not bool(bad_save.ok) and String(bad_save.reason) == "invalid_base_dir", "empty base_dir save fails cleanly")


func _test_first_run_empty_slot() -> void:
	var slot_dir: String = test_root + "/empty_slot"
	var store: RefCounted = WorldStore.new(slot_dir)
	var res: Dictionary = store.load_world()
	_check(not bool(res.ok), "empty slot load returns ok=false")
	_check(String(res.reason) == "no_save", "empty slot load returns reason=no_save")
	_check(not bool(res.recovered), "empty slot load returns recovered=false")
	_check(res.world is Dictionary and (res.world as Dictionary).is_empty(), "empty slot load returns empty world dict")
	_check(not DirAccess.dir_exists_absolute(ProjectSettings.globalize_path(slot_dir)), "empty slot load does not create directory")

	# 仅存在未提交的临时文件时仍视为无档，不能误读 .tmp
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(slot_dir))
	_write_raw_text(store.get_temp_path(), JSON.stringify({
		"schema": WorldStore.SCHEMA_ID,
		"version": WorldStore.FORMAT_VERSION,
		"world": _make_sample_world_v1(),
	}))
	var tmp_only: Dictionary = store.load_world()
	_check(not bool(tmp_only.ok) and String(tmp_only.reason) == "no_save", "orphan tmp file without primary/backup still returns no_save")


func _test_round_trip_and_backup_rotation() -> void:
	var slot_dir: String = test_root + "/round_trip"
	var store: RefCounted = WorldStore.new(slot_dir)
	var w1: Dictionary = _make_sample_world_v1()
	var w2: Dictionary = _make_sample_world_v2()

	var s1: Dictionary = store.save_world(w1)
	_check(bool(s1.ok) and String(s1.path) == store.get_save_path() and String(s1.reason) == "", "first save_world succeeds with expected path")
	_check(FileAccess.file_exists(store.get_save_path()), "primary world.json created on disk")
	_check(not FileAccess.file_exists(store.get_temp_path()), "temp file removed after successful save")
	_check(not FileAccess.file_exists(store.get_backup_path()), "first save has no prior backup yet")

	# 校验磁盘封装 schema / version
	var raw_parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(store.get_save_path()))
	_check(
		raw_parsed is Dictionary
		and String((raw_parsed as Dictionary).get("schema", "")) == WorldStore.SCHEMA_ID
		and int((raw_parsed as Dictionary).get("version", -1)) == WorldStore.FORMAT_VERSION
		and (raw_parsed as Dictionary).has("world"),
		"persisted envelope contains schema, version, and world"
	)

	# 使用新实例读回，验证完整往返
	var reader: RefCounted = WorldStore.new(slot_dir)
	var l1: Dictionary = reader.load_world()
	_check(bool(l1.ok) and not bool(l1.recovered) and String(l1.reason) == "", "round-trip load_world v1 succeeds cleanly")
	_check(_json_equal(l1.world, w1), "round-trip v1 payload matches exactly (CJK, nested dicts/arrays, floats, null)")
	_check(typeof((l1.world as Dictionary)["solar_hour"]) == TYPE_FLOAT, "loaded solar_hour is float")

	# 第二次保存应保留 v1 作为有效备份
	var s2: Dictionary = store.save_world(w2)
	_check(bool(s2.ok), "second save_world (v2) succeeds")
	_check(FileAccess.file_exists(store.get_backup_path()), "second save creates world.json.bak from previous valid save")
	_check(not FileAccess.file_exists(store.get_temp_path()), "temp file cleaned after second save")

	var l2: Dictionary = WorldStore.new(slot_dir).load_world()
	_check(bool(l2.ok) and not bool(l2.recovered) and _json_equal(l2.world, w2), "load_world returns v2 after second save")

	# 最小空世界 + 整型 solar_hour 往返
	var min_dir: String = test_root + "/minimal_slot"
	var min_store: RefCounted = WorldStore.new(min_dir)
	var w_min: Dictionary = {
		"active_scene": "",
		"scenes": {},
		"residents": {},
		"solar_hour": 0,
		"settlements": {},
	}
	var s_min: Dictionary = min_store.save_world(w_min)
	var l_min: Dictionary = min_store.load_world()
	_check(bool(s_min.ok) and bool(l_min.ok) and _json_equal(l_min.world, w_min), "minimal empty world with int solar_hour=0 round-trips")
	_check(typeof((l_min.world as Dictionary)["solar_hour"]) == TYPE_FLOAT, "minimal world solar_hour normalized to float")

	# Regression: an actual actor coordinate differs by one ULP after JSON.parse.
	w_min["residents"] = {"asya": {"pos": [-9.173539161682128906, 0.0, 1.0]}}
	var coordinates: Dictionary = min_store.save_world(w_min)
	_check(coordinates.ok, "real scene coordinates survive JSON rounding")

	# OS 绝对路径同样支持完整往返
	var abs_dir: String = ProjectSettings.globalize_path(test_root + "/abs_path_slot")
	var abs_store: RefCounted = WorldStore.new(abs_dir)
	var s_abs: Dictionary = abs_store.save_world(w1)
	var l_abs: Dictionary = WorldStore.new(abs_dir).load_world()
	_check(bool(s_abs.ok) and bool(l_abs.ok) and _json_equal(l_abs.world, w1), "OS absolute base_dir round-trips cleanly")


func _test_corruption_recovery_and_backup_protection() -> void:
	var slot_dir: String = test_root + "/corrupt_recovery"
	var store: RefCounted = WorldStore.new(slot_dir)
	var w1: Dictionary = _make_sample_world_v1()
	var w2: Dictionary = _make_sample_world_v2()
	var w3: Dictionary = _make_sample_world_v3()

	_check(bool(store.save_world(w1).ok), "setup save v1 for corruption recovery")
	_check(bool(store.save_world(w2).ok), "setup save v2 (v1 rotated into .bak)")

	# 1. 截断 JSON -> 从 .bak 恢复 v1
	_write_raw_text(store.get_save_path(), "{\"schema\":\"mai_valley_world\",\"version\":1,\"world\":{")
	var r_trunc: Dictionary = store.load_world()
	_check(bool(r_trunc.ok) and bool(r_trunc.recovered) and String(r_trunc.reason) == "recovered_from_backup", "truncated primary recovers from backup")
	_check(_json_equal(r_trunc.world, w1), "truncated primary recovered exact v1 backup")

	# 2. 含 NUL 字节的二进制破坏 -> 从 .bak 恢复 v1
	var nul_bytes: PackedByteArray = "{\"schema\":\"mai_valley_world\",\"version\":1}".to_utf8_buffer()
	nul_bytes.append(0)
	nul_bytes.append_array("corrupt".to_utf8_buffer())
	_write_raw_bytes(store.get_save_path(), nul_bytes)
	var r_nul: Dictionary = store.load_world()
	_check(bool(r_nul.ok) and bool(r_nul.recovered) and _json_equal(r_nul.world, w1), "NUL-corrupted primary recovers from backup")

	# 2b. JSON 字符串内夹杂非法 UTF-8 字节 -> 不得静默替换为 U+FFFD，必须从 .bak 恢复 v1
	var bad_utf8_prefix: PackedByteArray = "{\"schema\":\"mai_valley_world\",\"version\":1,\"world\":{\"active_scene\":\"".to_utf8_buffer()
	bad_utf8_prefix.append(0xFF)
	bad_utf8_prefix.append(0xFE)
	bad_utf8_prefix.append_array("\",\"scenes\":{},\"residents\":{},\"solar_hour\":10.5,\"settlements\":{}}}".to_utf8_buffer())
	_write_raw_bytes(store.get_save_path(), bad_utf8_prefix)
	var r_utf8: Dictionary = store.load_world()
	_check(bool(r_utf8.ok) and bool(r_utf8.recovered) and _json_equal(r_utf8.world, w1), "invalid UTF-8 inside JSON string rejected and recovered from backup")

	# 3. 0 字节空主档 -> 从 .bak 恢复 v1
	_write_raw_bytes(store.get_save_path(), PackedByteArray())
	var r_empty: Dictionary = store.load_world()
	_check(bool(r_empty.ok) and bool(r_empty.recovered) and _json_equal(r_empty.world, w1), "0-byte primary recovers from backup")

	# 4. 合法 JSON 但 schema 错误或 world 缺字段 -> 从 .bak 恢复 v1
	_write_raw_text(store.get_save_path(), JSON.stringify({
		"schema": "wrong_schema",
		"version": 1,
		"world": w2,
	}))
	var r_schema: Dictionary = store.load_world()
	_check(bool(r_schema.ok) and bool(r_schema.recovered) and _json_equal(r_schema.world, w1), "wrong-schema primary recovers from backup")

	_write_raw_text(store.get_save_path(), JSON.stringify({
		"schema": WorldStore.SCHEMA_ID,
		"version": 1,
		"world": {"active_scene": "x", "scenes": {}, "residents": {}, "solar_hour": "noon", "settlements": {}},
	}))
	var r_bad_world: Dictionary = store.load_world()
	_check(bool(r_bad_world.ok) and bool(r_bad_world.recovered) and _json_equal(r_bad_world.world, w1), "invalid-world primary recovers from backup")

	# 5. 关键防覆盖：主档损坏时执行新保存，绝不能把坏主档覆盖到好 .bak 上
	_write_raw_text(store.get_save_path(), "<<<CORRUPT_PRIMARY>>>")
	var s3: Dictionary = store.save_world(w3)
	_check(bool(s3.ok), "save_world succeeds over corrupt primary")
	var l3: Dictionary = store.load_world()
	_check(bool(l3.ok) and not bool(l3.recovered) and _json_equal(l3.world, w3), "new primary loads v3 after overwriting corrupt primary")
	# 再次破坏主档，确认 .bak 仍是完好的 v1（没有被 <<<CORRUPT_PRIMARY>>> 污染）
	_write_raw_text(store.get_save_path(), "<<<CORRUPT_AGAIN>>>")
	var r_still_v1: Dictionary = store.load_world()
	_check(bool(r_still_v1.ok) and bool(r_still_v1.recovered) and _json_equal(r_still_v1.world, w1), "good .bak preserved when saving over corrupt primary")

	# 6. 主档缺失仅剩 .bak -> 从 .bak 恢复 v1
	DirAccess.remove_absolute(ProjectSettings.globalize_path(store.get_save_path()))
	var r_missing_primary: Dictionary = store.load_world()
	_check(bool(r_missing_primary.ok) and bool(r_missing_primary.recovered) and _json_equal(r_missing_primary.world, w1), "missing primary recovers from valid backup")

	# 7. 主档与备份双双损坏 -> 明确失败不误报
	_write_raw_text(store.get_save_path(), "{bad_primary")
	_write_raw_text(store.get_backup_path(), "{bad_backup")
	var r_both_bad: Dictionary = store.load_world()
	_check(
		not bool(r_both_bad.ok)
		and not bool(r_both_bad.recovered)
		and String(r_both_bad.reason) == "corrupt_json"
		and (r_both_bad.world as Dictionary).is_empty(),
		"corrupt primary + corrupt backup fails cleanly with corrupt_json"
	)


func _test_future_and_invalid_versions() -> void:
	var w1: Dictionary = _make_sample_world_v1()
	var w2: Dictionary = _make_sample_world_v2()

	# 1. 单纯未来版本 (无备份)
	var fut_only_dir: String = test_root + "/future_only"
	var fut_only_store: RefCounted = WorldStore.new(fut_only_dir)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(fut_only_dir))
	_write_raw_text(fut_only_store.get_save_path(), JSON.stringify({
		"schema": WorldStore.SCHEMA_ID,
		"version": WorldStore.FORMAT_VERSION + 1,
		"saved_at_unix": 1800000000,
		"world": w2,
	}, "  ", false, true) + "\n")
	var l_fut1: Dictionary = fut_only_store.load_world()
	_check(not bool(l_fut1.ok) and not bool(l_fut1.recovered) and String(l_fut1.reason) == "future_version", "future version without backup rejected with reason=future_version")

	# 2. 未来版本主档 + 合法旧版 v1 备份：绝不能回退旧备份，且拒绝被旧版 save_world 覆盖
	var fut_bak_dir: String = test_root + "/future_with_backup"
	var fut_bak_store: RefCounted = WorldStore.new(fut_bak_dir)
	_check(bool(fut_bak_store.save_world(w1).ok), "setup v1 save before future-version test")
	_check(bool(fut_bak_store.save_world(w2).ok), "setup v2 save so valid v1 exists in .bak")
	var future_payload: String = JSON.stringify({
		"schema": WorldStore.SCHEMA_ID,
		"version": 99,
		"saved_at_unix": 1800000099,
		"world": w2,
	}, "  ", false, true) + "\n"
	_write_raw_text(fut_bak_store.get_save_path(), future_payload)

	var l_fut2: Dictionary = fut_bak_store.load_world()
	_check(
		not bool(l_fut2.ok)
		and not bool(l_fut2.recovered)
		and String(l_fut2.reason) == "future_version",
		"future version primary does NOT roll back to v1 backup"
	)

	var s_over_fut: Dictionary = fut_bak_store.save_world(w1)
	_check(
		not bool(s_over_fut.ok) and String(s_over_fut.reason) == "future_version",
		"save_world refuses to overwrite future_version primary"
	)
	_check(
		FileAccess.get_file_as_string(fut_bak_store.get_save_path()) == future_payload,
		"future_version primary remains untouched on disk after refused save"
	)

	# 3. 非法/过旧版本号 (0, 1.5, 字符串)
	var bad_ver_dir: String = test_root + "/bad_version"
	var bad_ver_store: RefCounted = WorldStore.new(bad_ver_dir)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(bad_ver_dir))

	_write_raw_text(bad_ver_store.get_save_path(), JSON.stringify({
		"schema": WorldStore.SCHEMA_ID,
		"version": 0,
		"world": w1,
	}))
	var l_zero: Dictionary = bad_ver_store.load_world()
	_check(not bool(l_zero.ok) and String(l_zero.reason) == "unsupported_version", "version=0 rejected as unsupported_version")

	_write_raw_text(bad_ver_store.get_save_path(), JSON.stringify({
		"schema": WorldStore.SCHEMA_ID,
		"version": 1.5,
		"world": w1,
	}))
	var l_frac: Dictionary = bad_ver_store.load_world()
	_check(not bool(l_frac.ok) and String(l_frac.reason) == "invalid_version", "fractional version=1.5 rejected as invalid_version")

	_write_raw_text(bad_ver_store.get_save_path(), JSON.stringify({
		"schema": WorldStore.SCHEMA_ID,
		"version": "1",
		"world": w1,
	}))
	var l_str: Dictionary = bad_ver_store.load_world()
	_check(not bool(l_str.ok) and String(l_str.reason) == "invalid_version", "string version='1' rejected as invalid_version")


func _test_write_failures_and_invalid_inputs() -> void:
	var w1: Dictionary = _make_sample_world_v1()
	var w2: Dictionary = _make_sample_world_v2()

	# 1. 非法 world 输入不得覆盖现有好档
	var invalid_dir: String = test_root + "/invalid_inputs"
	var invalid_store: RefCounted = WorldStore.new(invalid_dir)
	_check(bool(invalid_store.save_world(w1).ok), "setup valid save before invalid-input checks")

	var missing_key: Dictionary = w2.duplicate(true)
	missing_key.erase("settlements")
	_check(not bool(invalid_store.save_world(missing_key).ok), "reject world missing required key")

	var nan_hour: Dictionary = w2.duplicate(true)
	nan_hour["solar_hour"] = NAN
	_check(not bool(invalid_store.save_world(nan_hour).ok), "reject world with NaN solar_hour")

	var oob_hour: Dictionary = w2.duplicate(true)
	oob_hour["solar_hour"] = 25.0
	_check(not bool(invalid_store.save_world(oob_hour).ok), "reject world with out-of-range solar_hour=25.0")

	var non_json_vec: Dictionary = w2.duplicate(true)
	(non_json_vec["scenes"] as Dictionary)["res://bad_vec.json"] = {"pos": Vector3(1, 2, 3)}
	_check(not bool(invalid_store.save_world(non_json_vec).ok), "reject world containing non-JSON Vector3")

	var non_dict_scene: Dictionary = w2.duplicate(true)
	(non_dict_scene["scenes"] as Dictionary)["res://bad_scene.json"] = "not_a_dict"
	_check(not bool(invalid_store.save_world(non_dict_scene).ok), "reject scenes entry whose value is not Dictionary")

	var empty_scene_key: Dictionary = w2.duplicate(true)
	(empty_scene_key["scenes"] as Dictionary)[""] = {}
	_check(not bool(invalid_store.save_world(empty_scene_key).ok), "reject scenes entry with empty path key")

	var int_key_dict: Dictionary = w2.duplicate(true)
	(int_key_dict["residents"] as Dictionary)[123] = {"name": "bad_key"}
	_check(not bool(invalid_store.save_world(int_key_dict).ok), "reject non-String Dictionary key inside world")

	var cyclic_arr: Array = []
	cyclic_arr.append(cyclic_arr)
	var cyclic_world: Dictionary = w2.duplicate(true)
	(cyclic_world["settlements"] as Dictionary)["cycle"] = cyclic_arr
	_check(not bool(invalid_store.save_world(cyclic_world).ok), "reject cyclic reference via depth limit")
	cyclic_arr.clear() # 解除循环引用避免泄漏

	var after_invalid: Dictionary = invalid_store.load_world()
	_check(bool(after_invalid.ok) and not bool(after_invalid.recovered) and _json_equal(after_invalid.world, w1), "good save untouched after all rejected invalid inputs")

	# 2. base_dir 被同名普通文件占据 -> 目录创建失败不误报
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(test_root))
	var blocked_base: String = test_root + "/blocked_by_file"
	_write_raw_text(blocked_base, "not_a_directory")
	var blocked_store: RefCounted = WorldStore.new(blocked_base)
	var s_blocked: Dictionary = blocked_store.save_world(w1)
	_check(not bool(s_blocked.ok) and String(s_blocked.reason) == "dir_create_failed", "save_world fails cleanly when base_dir is a regular file")

	# 3. 临时路径被同名目录占据 -> 写临时文件失败且现有好档完好
	var tmp_block_dir: String = test_root + "/tmp_blocked"
	var tmp_block_store: RefCounted = WorldStore.new(tmp_block_dir)
	_check(bool(tmp_block_store.save_world(w1).ok), "setup valid save before tmp-blocked failure test")
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(tmp_block_store.get_temp_path()))
	var s_tmp_fail: Dictionary = tmp_block_store.save_world(w2)
	_check(not bool(s_tmp_fail.ok) and String(s_tmp_fail.reason) == "temp_write_failed", "save_world fails cleanly when temp path is blocked by a directory")
	var l_after_tmp_fail: Dictionary = tmp_block_store.load_world()
	_check(bool(l_after_tmp_fail.ok) and not bool(l_after_tmp_fail.recovered) and _json_equal(l_after_tmp_fail.world, w1), "existing good save intact after temp write failure")

	# 4. 备份路径被同名目录占据 -> 备份失败且拒绝覆盖现有好档，临时文件被清理
	var bak_block_dir: String = test_root + "/bak_blocked"
	var bak_block_store: RefCounted = WorldStore.new(bak_block_dir)
	_check(bool(bak_block_store.save_world(w1).ok), "setup valid save before backup-blocked failure test")
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(bak_block_store.get_backup_path()))
	var s_bak_fail: Dictionary = bak_block_store.save_world(w2)
	_check(not bool(s_bak_fail.ok) and String(s_bak_fail.reason) == "backup_failed", "save_world fails cleanly when backup path is blocked by a directory")
	_check(not FileAccess.file_exists(bak_block_store.get_temp_path()), "temp file cleaned up after backup failure")
	var l_after_bak_fail: Dictionary = bak_block_store.load_world()
	_check(bool(l_after_bak_fail.ok) and not bool(l_after_bak_fail.recovered) and _json_equal(l_after_bak_fail.world, w1), "existing good save intact after backup failure")

	# 5. 只读目录权限写失败 (POSIX EACCES) -> 失败不误报且好档完好
	if OS.get_name() != "Windows":
		var ro_dir: String = test_root + "/readonly_dir"
		var ro_store: RefCounted = WorldStore.new(ro_dir)
		_check(bool(ro_store.save_world(w1).ok), "setup valid save before read-only directory test")
		var ro_abs: String = ProjectSettings.globalize_path(ro_dir)
		var uid_out: Array = []
		OS.execute("id", ["-u"], uid_out)
		var is_root: bool = not uid_out.is_empty() and String(uid_out[0]).strip_edges() == "0"
		if not is_root:
			var chmod_rc: int = OS.execute("chmod", ["500", ro_abs])
			_check(chmod_rc == 0, "chmod 500 applied to read-only test directory")
			var s_ro: Dictionary = ro_store.save_world(w2)
			_check(not bool(s_ro.ok) and String(s_ro.reason) == "temp_write_failed", "read-only directory save fails cleanly without false positive")
			var l_ro: Dictionary = ro_store.load_world()
			_check(bool(l_ro.ok) and not bool(l_ro.recovered) and _json_equal(l_ro.world, w1), "good save intact after read-only write failure")
			OS.execute("chmod", ["700", ro_abs])

			# 6. 现有主档不可读 (chmod 000) -> 拒绝覆盖未知内容，恢复权限后原档完好
			var unrd_dir: String = test_root + "/unreadable_primary"
			var unrd_store: RefCounted = WorldStore.new(unrd_dir)
			_check(bool(unrd_store.save_world(w1).ok), "setup valid save before unreadable-primary test")
			var unrd_file_abs: String = ProjectSettings.globalize_path(unrd_store.get_save_path())
			var chmod_f_rc: int = OS.execute("chmod", ["000", unrd_file_abs])
			_check(chmod_f_rc == 0, "chmod 000 applied to existing world.json")
			var s_unrd: Dictionary = unrd_store.save_world(w2)
			_check(not bool(s_unrd.ok) and String(s_unrd.reason) == "read_failed", "save_world refuses to overwrite unreadable existing primary")
			OS.execute("chmod", ["600", unrd_file_abs])
			var l_unrd: Dictionary = unrd_store.load_world()
			_check(bool(l_unrd.ok) and not bool(l_unrd.recovered) and _json_equal(l_unrd.world, w1), "unreadable existing primary remained untouched on disk")


func _test_v2_format_v1_compat_and_strict_schema() -> void:
	_check(WorldStore.FORMAT_VERSION == 2 and WorldStore.MIN_SUPPORTED_VERSION == 1, "WorldStore FORMAT_VERSION == 2 and MIN_SUPPORTED_VERSION == 1")
	var v1_dir: String = test_root + "/v1_compat_slot"
	var store: RefCounted = WorldStore.new(v1_dir)
	var w1: Dictionary = _make_sample_world_v1()
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(v1_dir))
	_write_raw_text(store.get_save_path(), JSON.stringify({
		"schema": WorldStore.SCHEMA_ID,
		"version": 1,
		"saved_at_unix": 1750000000,
		"world": w1,
	}, "  ", false, true) + "\n")
	var l_v1: Dictionary = store.load_world()
	_check(bool(l_v1.ok) and _json_equal(l_v1.world, w1), "v1 save loads cleanly under FORMAT_VERSION=2")

	# Strict validation of settings, gameplay, and weather_algo_version
	var bad_set: Dictionary = w1.duplicate(true)
	bad_set["settings"] = {"hemisphere": "north", "ambience_muted": "not_a_bool"}
	_check(not bool(store.save_world(bad_set).ok) and String(store.save_world(bad_set).reason) == "invalid_settings", "reject non-bool settings field")

	var bad_corner: Dictionary = w1.duplicate(true)
	bad_corner["settings"] = {"companion_corner": "middle"}
	_check(not bool(store.save_world(bad_corner).ok) and String(store.save_world(bad_corner).reason) == "invalid_settings", "reject invalid companion_corner enum")

	var bad_gp: Dictionary = w1.duplicate(true)
	bad_gp["gameplay"] = {"economy": "not_a_dict"}
	_check(not bool(store.save_world(bad_gp).ok) and String(store.save_world(bad_gp).reason) == "invalid_gameplay", "reject non-Dictionary gameplay module entry")

	var bad_wav: Dictionary = w1.duplicate(true)
	bad_wav["weather_algo_version"] = 99
	_check(not bool(store.save_world(bad_wav).ok) and String(store.save_world(bad_wav).reason) == "invalid_weather_algo_version", "reject unsupported weather_algo_version")

	var good_v2: Dictionary = w1.duplicate(true)
	good_v2["world_epoch"] = 2
	good_v2["weather_algo_version"] = 1
	good_v2["gameplay"] = {"economy": {"wallets": {"player": 600}}}
	good_v2["settings"] = {"hemisphere": "south", "ambience_muted": true, "sfx_muted": false, "compact_window": false, "always_on_top": false, "companion_corner": "top_left", "onboarded": true}
	var s_v2: Dictionary = store.save_world(good_v2)
	_check(bool(s_v2.ok), "valid v2 payload with gameplay/settings/weather_algo_version saves cleanly")
	var raw_v2: Variant = JSON.parse_string(FileAccess.get_file_as_string(store.get_save_path()))
	_check(raw_v2 is Dictionary and int((raw_v2 as Dictionary).get("version", -1)) == 2, "persisted envelope writes version=2")

	# rotate_backup=false preserves existing .bak bytes
	var bak_before: String = FileAccess.get_file_as_string(store.get_backup_path())
	good_v2["world_epoch"] = 3
	var s_norot: Dictionary = store.save_world(good_v2, {"rotate_backup": false, "saved_at_unix": 1750000123})
	_check(bool(s_norot.ok), "save_world with rotate_backup=false succeeds")
	_check(FileAccess.get_file_as_string(store.get_backup_path()) == bak_before, "rotate_backup=false preserves existing .bak intact")


func _write_raw_text(path: String, text: String) -> void:
	_write_raw_bytes(path, text.to_utf8_buffer())


func _write_raw_bytes(path: String, data: PackedByteArray) -> void:
	var f: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	if f != null:
		f.store_buffer(data)
		f.flush()
		f.close()


func _json_equal(a: Variant, b: Variant) -> bool:
	var ta: int = typeof(a)
	var tb: int = typeof(b)
	if (ta == TYPE_INT or ta == TYPE_FLOAT) and (tb == TYPE_INT or tb == TYPE_FLOAT):
		return float(a) == float(b)
	if ta != tb:
		return false
	match ta:
		TYPE_NIL:
			return true
		TYPE_BOOL, TYPE_STRING:
			return a == b
		TYPE_ARRAY:
			var aa: Array = a
			var bb: Array = b
			if aa.size() != bb.size():
				return false
			for i in range(aa.size()):
				if not _json_equal(aa[i], bb[i]):
					return false
			return true
		TYPE_DICTIONARY:
			var da: Dictionary = a
			var db: Dictionary = b
			if da.size() != db.size():
				return false
			for k in da.keys():
				if not db.has(k):
					return false
				if not _json_equal(da[k], db[k]):
					return false
			return true
		_:
			return false


func _cleanup_dir_recursive(path: String) -> void:
	var abs_path: String = ProjectSettings.globalize_path(path)
	if not DirAccess.dir_exists_absolute(abs_path):
		return
	if OS.get_name() != "Windows":
		OS.execute("chmod", ["-R", "u+rwx", abs_path])
	var dir: DirAccess = DirAccess.open(abs_path)
	if dir == null:
		return
	dir.list_dir_begin()
	var entry: String = dir.get_next()
	while not entry.is_empty():
		if entry != "." and entry != "..":
			var child: String = abs_path.path_join(entry)
			if dir.current_is_dir():
				_cleanup_dir_recursive(child)
			else:
				DirAccess.remove_absolute(child)
		entry = dir.get_next()
	dir.list_dir_end()
	DirAccess.remove_absolute(abs_path)
