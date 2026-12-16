extends RefCounted
## Mai Valley v3 · 阶段一世界存档持久化存储模块
## 面向 preload 使用，不依赖全局 class_name 缓存。
##
## 磁盘布局 (位于 base_dir 下):
##   world.json         主存档 (封装 schema / version / saved_at_unix / world)
##   world.json.bak     上一份经校验有效的完整备份
##   world.json.tmp     写入与读回校验临时文件 (仅写入期间短暂存在)
##   world.json.bak.tmp 轮转备份临时文件 (仅备份轮转期间短暂存在)

const DEFAULT_BASE_DIR: String = "user://worlds/default"
const ItemLedger = preload("res://scripts/valley_item_ledger.gd")
const JournalLedger = preload("res://scripts/valley_journal_ledger.gd")
const WorldClock = preload("res://scripts/valley_world_clock.gd")
const WeatherModel = preload("res://scripts/valley_weather_model.gd")
const SCHEMA_ID: String = "mai_valley_world"
const FORMAT_VERSION: int = 2
const MIN_SUPPORTED_VERSION: int = 1

const VALID_HEMISPHERES: PackedStringArray = ["north", "south"]
const VALID_COMPANION_CORNERS: PackedStringArray = ["bottom_right", "bottom_left", "top_right", "top_left"]
const BOOL_SETTING_KEYS: PackedStringArray = [
	"ambience_muted",
	"sfx_muted",
	"compact_window",
	"always_on_top",
	"onboarded",
]

const SAVE_FILENAME: String = "world.json"
const BACKUP_FILENAME: String = "world.json.bak"
const TEMP_FILENAME: String = "world.json.tmp"
const BACKUP_TEMP_FILENAME: String = "world.json.bak.tmp"

const MAX_JSON_DEPTH: int = 64
const REQUIRED_WORLD_KEYS: PackedStringArray = [
	"active_scene",
	"scenes",
	"residents",
	"solar_hour",
	"settlements",
]

var base_dir: String = DEFAULT_BASE_DIR


func _init(p_base_dir: String = DEFAULT_BASE_DIR) -> void:
	base_dir = _normalize_dir(p_base_dir)


func get_base_dir() -> String:
	return base_dir


func get_save_path() -> String:
	return _join_path(base_dir, SAVE_FILENAME)


func get_backup_path() -> String:
	return _join_path(base_dir, BACKUP_FILENAME)


func get_temp_path() -> String:
	return _join_path(base_dir, TEMP_FILENAME)


func save_world(world: Dictionary, options: Dictionary = {}) -> Dictionary:
	if not _is_valid_base_dir(base_dir):
		return {"ok": false, "path": "", "reason": "invalid_base_dir"}

	var rotate_backup: bool = bool(options.get("rotate_backup", true))
	var saved_at_override: int = int(options.get("saved_at_unix", -1))

	var save_path: String = get_save_path()
	var bak_path: String = get_backup_path()
	var tmp_path: String = get_temp_path()
	var bak_tmp_path: String = _join_path(base_dir, BACKUP_TEMP_FILENAME)

	# 1. 先校验输入字典有效性，非法数据绝不触碰磁盘上的现有好档或备份。
	var validation: Dictionary = _validate_world(world)
	if not bool(validation["ok"]):
		return {"ok": false, "path": save_path, "reason": String(validation["reason"])}

	var normalized_world: Dictionary = _normalize_world(world)

	# 2. 确保目录存在且不是同名普通文件。
	var dir_abs: String = _globalize(base_dir)
	if FileAccess.file_exists(dir_abs) and not DirAccess.dir_exists_absolute(dir_abs):
		return {"ok": false, "path": save_path, "reason": "dir_create_failed"}
	var mk_err: Error = DirAccess.make_dir_recursive_absolute(dir_abs)
	if mk_err != OK or not DirAccess.dir_exists_absolute(dir_abs):
		return {"ok": false, "path": save_path, "reason": "dir_create_failed"}

	var save_abs: String = _globalize(save_path)
	var bak_abs: String = _globalize(bak_path)
	var tmp_abs: String = _globalize(tmp_path)
	var bak_tmp_abs: String = _globalize(bak_tmp_path)

	if DirAccess.dir_exists_absolute(save_abs):
		return {"ok": false, "path": save_path, "reason": "target_is_directory"}

	# 3. 检查现有存档：拒绝覆盖未来版本或不可读存档；仅对有效旧档做备份轮转，防止损坏覆盖好备份。
	var existing_is_valid: bool = false
	var existing_raw_bytes: PackedByteArray = PackedByteArray()
	if FileAccess.file_exists(save_path):
		var existing: Dictionary = _read_and_validate_file(save_path)
		if bool(existing["ok"]):
			existing_is_valid = true
			existing_raw_bytes = existing["raw_bytes"]
		else:
			var existing_reason: String = String(existing["reason"])
			if existing_reason == "future_version":
				return {"ok": false, "path": save_path, "reason": "future_version"}
			if existing_reason == "read_failed":
				return {"ok": false, "path": save_path, "reason": "read_failed"}
	elif FileAccess.file_exists(bak_path):
		var bak_check: Dictionary = _read_and_validate_file(bak_path)
		if not bool(bak_check["ok"]) and String(bak_check["reason"]) == "future_version":
			return {"ok": false, "path": save_path, "reason": "future_version"}

	# 4. 封装 schema / version 并序列化。
	var saved_ts: int = saved_at_override if saved_at_override >= 0 else int(Time.get_unix_time_from_system())
	var envelope: Dictionary = {
		"schema": SCHEMA_ID,
		"version": FORMAT_VERSION,
		"saved_at_unix": saved_ts,
		"world": normalized_world,
	}
	var payload_text: String = JSON.stringify(envelope, "  ", false, true) + "\n"
	var payload_bytes: PackedByteArray = payload_text.to_utf8_buffer()
	if payload_bytes.is_empty():
		return {"ok": false, "path": save_path, "reason": "serialize_failed"}

	# 5. 写入临时文件并执行字节级读回校验。
	if not _write_and_verify_bytes(tmp_path, payload_bytes):
		_remove_file_if_exists(tmp_path)
		return {"ok": false, "path": save_path, "reason": "temp_write_failed"}

	# 6. 通过同一套解析与校验流程读回临时文件，确认结构完整且与目标 world 一致。
	var verified: Dictionary = _read_and_validate_file(tmp_path)
	if not bool(verified["ok"]) or not _json_values_equal(verified["world"], normalized_world):
		_remove_file_if_exists(tmp_path)
		return {"ok": false, "path": save_path, "reason": "verify_failed"}

	# 7. 若现有主档有效，先通过独立临时文件安全刷新 .bak，确保替换主档前已有上一份有效备份。
	if existing_is_valid and rotate_backup:
		if DirAccess.dir_exists_absolute(bak_abs) or DirAccess.dir_exists_absolute(bak_tmp_abs):
			_remove_file_if_exists(tmp_path)
			return {"ok": false, "path": save_path, "reason": "backup_failed"}
		if not _write_and_verify_bytes(bak_tmp_path, existing_raw_bytes):
			_remove_file_if_exists(bak_tmp_path)
			_remove_file_if_exists(tmp_path)
			return {"ok": false, "path": save_path, "reason": "backup_failed"}
		var bak_rename_err: Error = DirAccess.rename_absolute(bak_tmp_abs, bak_abs)
		if bak_rename_err != OK:
			_remove_file_if_exists(bak_tmp_path)
			_remove_file_if_exists(tmp_path)
			return {"ok": false, "path": save_path, "reason": "backup_failed"}
		var bak_verify: Dictionary = _read_file_bytes(bak_path)
		if not bool(bak_verify["ok"]) or (bak_verify["bytes"] as PackedByteArray) != existing_raw_bytes:
			_remove_file_if_exists(tmp_path)
			return {"ok": false, "path": save_path, "reason": "backup_failed"}

	# 8. 原子替换主档并再次读回确认，绝不误报成功。
	var promote_err: Error = DirAccess.rename_absolute(tmp_abs, save_abs)
	if promote_err != OK:
		_remove_file_if_exists(tmp_path)
		return {"ok": false, "path": save_path, "reason": "replace_failed"}

	var final_read: Dictionary = _read_file_bytes(save_path)
	if not bool(final_read["ok"]) or (final_read["bytes"] as PackedByteArray) != payload_bytes:
		return {"ok": false, "path": save_path, "reason": "verify_failed"}

	return {"ok": true, "path": save_path, "reason": ""}


func load_world() -> Dictionary:
	if not _is_valid_base_dir(base_dir):
		return {"ok": false, "world": {}, "recovered": false, "reason": "invalid_base_dir"}

	var save_path: String = get_save_path()
	var bak_path: String = get_backup_path()
	var save_abs: String = _globalize(save_path)
	var bak_abs: String = _globalize(bak_path)

	var primary_exists: bool = FileAccess.file_exists(save_path) or DirAccess.dir_exists_absolute(save_abs)
	var backup_exists: bool = FileAccess.file_exists(bak_path) or DirAccess.dir_exists_absolute(bak_abs)

	if not primary_exists and not backup_exists:
		return {"ok": false, "world": {}, "recovered": false, "reason": "no_save"}

	if primary_exists:
		var primary: Dictionary = _read_and_validate_file(save_path)
		if bool(primary["ok"]):
			return {
				"ok": true,
				"world": primary["world"],
				"saved_at_unix": int(primary.get("saved_at_unix", 0)),
				"recovered": false,
				"reason": "",
			}
		var primary_reason: String = String(primary["reason"])
		# 未来版本绝不静默回退旧备份，避免回档或后续写入覆盖更新版本存档。
		if primary_reason == "future_version":
			return {"ok": false, "world": {}, "recovered": false, "reason": "future_version"}

		if backup_exists:
			var backup: Dictionary = _read_and_validate_file(bak_path)
			if bool(backup["ok"]):
				return {
					"ok": true,
					"world": backup["world"],
					"saved_at_unix": int(backup.get("saved_at_unix", 0)),
					"recovered": true,
					"reason": "recovered_from_backup",
				}
			if String(backup["reason"]) == "future_version":
				return {"ok": false, "world": {}, "recovered": false, "reason": "future_version"}

		return {"ok": false, "world": {}, "recovered": false, "reason": primary_reason}

	# 主档缺失但存在备份：尝试从备份恢复。
	var fallback: Dictionary = _read_and_validate_file(bak_path)
	if bool(fallback["ok"]):
		return {
			"ok": true,
			"world": fallback["world"],
			"saved_at_unix": int(fallback.get("saved_at_unix", 0)),
			"recovered": true,
			"reason": "recovered_from_backup",
		}
	return {
		"ok": false,
		"world": {},
		"recovered": false,
		"reason": String(fallback["reason"]),
	}


func _read_and_validate_file(path: String) -> Dictionary:
	var read_res: Dictionary = _read_file_bytes(path)
	if not bool(read_res["ok"]):
		return {
			"ok": false,
			"world": {},
			"raw_bytes": PackedByteArray(),
			"reason": String(read_res["reason"]),
		}

	var raw_bytes: PackedByteArray = read_res["bytes"]
	if raw_bytes.is_empty() or raw_bytes.has(0):
		return {"ok": false, "world": {}, "raw_bytes": raw_bytes, "reason": "corrupt_json"}

	var text: String = raw_bytes.get_string_from_utf8()
	if text.to_utf8_buffer() != raw_bytes or text.strip_edges().is_empty():
		return {"ok": false, "world": {}, "raw_bytes": raw_bytes, "reason": "corrupt_json"}

	var parser: JSON = JSON.new()
	if parser.parse(text) != OK:
		return {"ok": false, "world": {}, "raw_bytes": raw_bytes, "reason": "corrupt_json"}

	var root_data: Variant = parser.data
	if typeof(root_data) != TYPE_DICTIONARY:
		return {"ok": false, "world": {}, "raw_bytes": raw_bytes, "reason": "invalid_envelope"}

	var env: Dictionary = root_data
	if not env.has("schema") or typeof(env["schema"]) != TYPE_STRING or String(env["schema"]) != SCHEMA_ID:
		return {"ok": false, "world": {}, "raw_bytes": raw_bytes, "reason": "invalid_schema"}

	if not env.has("version"):
		return {"ok": false, "world": {}, "raw_bytes": raw_bytes, "reason": "invalid_version"}
	var raw_ver: Variant = env["version"]
	if not (typeof(raw_ver) == TYPE_INT or typeof(raw_ver) == TYPE_FLOAT):
		return {"ok": false, "world": {}, "raw_bytes": raw_bytes, "reason": "invalid_version"}
	var ver_f: float = float(raw_ver)
	if is_nan(ver_f) or is_inf(ver_f) or floor(ver_f) != ver_f:
		return {"ok": false, "world": {}, "raw_bytes": raw_bytes, "reason": "invalid_version"}
	var ver_i: int = int(ver_f)
	if ver_i > FORMAT_VERSION:
		return {"ok": false, "world": {}, "raw_bytes": raw_bytes, "reason": "future_version"}
	if ver_i < MIN_SUPPORTED_VERSION:
		return {"ok": false, "world": {}, "raw_bytes": raw_bytes, "reason": "unsupported_version"}

	if env.has("saved_at_unix"):
		var raw_ts: Variant = env["saved_at_unix"]
		if not (typeof(raw_ts) == TYPE_INT or typeof(raw_ts) == TYPE_FLOAT):
			return {"ok": false, "world": {}, "raw_bytes": raw_bytes, "reason": "invalid_envelope"}
		var ts_f: float = float(raw_ts)
		if is_nan(ts_f) or is_inf(ts_f) or ts_f < 0.0:
			return {"ok": false, "world": {}, "raw_bytes": raw_bytes, "reason": "invalid_envelope"}

	if not env.has("world"):
		return {"ok": false, "world": {}, "raw_bytes": raw_bytes, "reason": "invalid_world"}
	var world_val: Variant = env["world"]
	var world_check: Dictionary = _validate_world(world_val)
	if not bool(world_check["ok"]):
		return {
			"ok": false,
			"world": {},
			"raw_bytes": raw_bytes,
			"reason": String(world_check["reason"]),
		}

	var world_dict: Dictionary = _normalize_world(world_val as Dictionary)
	var saved_unix: int = int(float(env.get("saved_at_unix", 0))) if env.has("saved_at_unix") else 0
	return {"ok": true, "world": world_dict, "saved_at_unix": saved_unix, "raw_bytes": raw_bytes, "reason": ""}


func _validate_world(world: Variant) -> Dictionary:
	if typeof(world) != TYPE_DICTIONARY:
		return {"ok": false, "reason": "invalid_world"}
	var w: Dictionary = world
	for req_key in REQUIRED_WORLD_KEYS:
		if not w.has(req_key):
			return {"ok": false, "reason": "invalid_world"}

	if typeof(w["active_scene"]) != TYPE_STRING:
		return {"ok": false, "reason": "invalid_world"}
	if typeof(w["scenes"]) != TYPE_DICTIONARY:
		return {"ok": false, "reason": "invalid_world"}
	if typeof(w["residents"]) != TYPE_DICTIONARY:
		return {"ok": false, "reason": "invalid_world"}
	if typeof(w["settlements"]) != TYPE_DICTIONARY:
		return {"ok": false, "reason": "invalid_world"}

	var raw_hour: Variant = w["solar_hour"]
	if not (typeof(raw_hour) == TYPE_FLOAT or typeof(raw_hour) == TYPE_INT):
		return {"ok": false, "reason": "invalid_world"}
	var hour_f: float = float(raw_hour)
	if is_nan(hour_f) or is_inf(hour_f) or hour_f < 0.0 or hour_f > 24.0:
		return {"ok": false, "reason": "invalid_world"}

	var scenes_dict: Dictionary = w["scenes"]
	for scene_key in scenes_dict.keys():
		if typeof(scene_key) != TYPE_STRING or String(scene_key).is_empty():
			return {"ok": false, "reason": "invalid_world"}
		if typeof(scenes_dict[scene_key]) != TYPE_DICTIONARY:
			return {"ok": false, "reason": "invalid_world"}

	if w.has("items"):
		var items_check: Dictionary = ItemLedger.validate_items_dict(w["items"])
		if not bool(items_check.get("ok", false)):
			return {"ok": false, "reason": String(items_check.get("reason", "invalid_items"))}

	if w.has("activities"):
		var acts_v: Variant = w["activities"]
		if not (acts_v is Dictionary):
			return {"ok": false, "reason": "invalid_activities"}
		var acts_d: Dictionary = acts_v
		for cid_k in acts_d.keys():
			if typeof(cid_k) != TYPE_STRING or String(cid_k).strip_edges().is_empty():
				return {"ok": false, "reason": "invalid_activities"}
			var av: Variant = acts_d[cid_k]
			if not (av is Dictionary):
				return {"ok": false, "reason": "invalid_activities"}
			var ad: Dictionary = av
			if not (String(ad.get("kind", "")) in ["reading"]):
				return {"ok": false, "reason": "invalid_activities"}
			if not (String(ad.get("phase", "")) in ["fetching_book", "seeking_seat", "reading", "putting_away"]):
				return {"ok": false, "reason": "invalid_activities"}
			if typeof(ad.get("scene_path", "")) != TYPE_STRING or String(ad.get("scene_path", "")).is_empty():
				return {"ok": false, "reason": "invalid_activities"}
			var el_v: Variant = ad.get("session_elapsed_s", 0.0)
			var dur_v: Variant = ad.get("target_duration_s", 16.0)
			if not (el_v is int or el_v is float) or not is_finite(float(el_v)) or float(el_v) < 0.0:
				return {"ok": false, "reason": "invalid_activities"}
			if not (dur_v is int or dur_v is float) or not is_finite(float(dur_v)) or float(dur_v) <= 0.0:
				return {"ok": false, "reason": "invalid_activities"}

	if w.has("journal"):
		var j_check: Dictionary = JournalLedger.validate_entries(w["journal"])
		if not bool(j_check.get("ok", false)):
			return {"ok": false, "reason": String(j_check.get("reason", "invalid_journal"))}

	if w.has("world_epoch"):
		var raw_ep: Variant = w["world_epoch"]
		if not (raw_ep is int or raw_ep is float):
			return {"ok": false, "reason": "invalid_world_epoch"}
		var ep_f: float = float(raw_ep)
		if is_nan(ep_f) or is_inf(ep_f) or floor(ep_f) != ep_f or int(ep_f) < 1:
			return {"ok": false, "reason": "invalid_world_epoch"}

	if w.has("clock"):
		var clk_check: Dictionary = WorldClock.validate_state(w["clock"])
		if not bool(clk_check.get("ok", false)):
			return {"ok": false, "reason": String(clk_check.get("reason", "invalid_clock"))}

	for opt_dict_key in ["economy", "garden", "encyclopedia", "household"]:
		if w.has(opt_dict_key) and not (w[opt_dict_key] is Dictionary):
			return {"ok": false, "reason": "invalid_" + opt_dict_key}

	if w.has("gameplay"):
		var gp_check: Dictionary = validate_gameplay(w["gameplay"])
		if not bool(gp_check.get("ok", false)):
			return {"ok": false, "reason": String(gp_check.get("reason", "invalid_gameplay"))}

	if w.has("settings"):
		var st_check: Dictionary = validate_settings(w["settings"])
		if not bool(st_check.get("ok", false)):
			return {"ok": false, "reason": String(st_check.get("reason", "invalid_settings"))}

	if w.has("weather_algo_version"):
		var raw_wav: Variant = w["weather_algo_version"]
		if not (raw_wav is int or raw_wav is float):
			return {"ok": false, "reason": "invalid_weather_algo_version"}
		var wav_f: float = float(raw_wav)
		if is_nan(wav_f) or is_inf(wav_f) or floor(wav_f) != wav_f:
			return {"ok": false, "reason": "invalid_weather_algo_version"}
		var wav_i: int = int(wav_f)
		if wav_i < 1 or wav_i > WeatherModel.WEATHER_ALGO_VERSION:
			return {"ok": false, "reason": "invalid_weather_algo_version"}

	if w.has("world_seed"):
		var raw_seed: Variant = w["world_seed"]
		if not (raw_seed is int or raw_seed is float):
			return {"ok": false, "reason": "invalid_world_seed"}
		var seed_f: float = float(raw_seed)
		if is_nan(seed_f) or is_inf(seed_f) or floor(seed_f) != seed_f:
			return {"ok": false, "reason": "invalid_world_seed"}

	if w.has("island_name"):
		if typeof(w["island_name"]) != TYPE_STRING or String(w["island_name"]).length() > 64:
			return {"ok": false, "reason": "invalid_island_name"}

	if not _is_pure_json(w, 0):
		return {"ok": false, "reason": "invalid_world"}

	return {"ok": true, "reason": ""}


func _normalize_world(world: Dictionary) -> Dictionary:
	var copy: Dictionary = world.duplicate(true)
	copy["solar_hour"] = float(world["solar_hour"])
	return copy


func _is_pure_json(value: Variant, depth: int) -> bool:
	if depth > MAX_JSON_DEPTH:
		return false
	match typeof(value):
		TYPE_NIL, TYPE_BOOL, TYPE_INT, TYPE_STRING:
			return true
		TYPE_FLOAT:
			var f: float = float(value)
			return not is_nan(f) and not is_inf(f)
		TYPE_ARRAY:
			var arr: Array = value
			for item in arr:
				if not _is_pure_json(item, depth + 1):
					return false
			return true
		TYPE_DICTIONARY:
			var d: Dictionary = value
			for k in d.keys():
				if typeof(k) != TYPE_STRING:
					return false
				if not _is_pure_json(d[k], depth + 1):
					return false
			return true
		_:
			return false


func _json_values_equal(a: Variant, b: Variant, depth: int = 0) -> bool:
	if depth > MAX_JSON_DEPTH:
		return false
	var ta: int = typeof(a)
	var tb: int = typeof(b)
	if (ta == TYPE_INT or ta == TYPE_FLOAT) and (tb == TYPE_INT or tb == TYPE_FLOAT):
		var fa: float = float(a)
		var fb: float = float(b)
		if is_nan(fa) or is_inf(fa) or is_nan(fb) or is_inf(fb):
			return false
		# Full-precision JSON can still round an actor coordinate by one ULP.
		# Keep integer fields exact. File contents are also verified byte for byte.
		if ta == TYPE_INT or tb == TYPE_INT:
			return fa == fb
		return absf(fa - fb) <= 1.0e-14 * maxf(1.0, maxf(absf(fa), absf(fb)))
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
				if not _json_values_equal(aa[i], bb[i], depth + 1):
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
				if not _json_values_equal(da[k], db[k], depth + 1):
					return false
			return true
		_:
			return false


func _read_file_bytes(path: String) -> Dictionary:
	var abs_path: String = _globalize(path)
	if DirAccess.dir_exists_absolute(abs_path):
		return {"ok": false, "bytes": PackedByteArray(), "reason": "target_is_directory"}
	var f: FileAccess = FileAccess.open(path, FileAccess.READ)
	if f == null:
		return {"ok": false, "bytes": PackedByteArray(), "reason": "read_failed"}
	var expected_len: int = int(f.get_length())
	var raw: PackedByteArray = f.get_buffer(expected_len)
	var err: Error = f.get_error()
	f.close()
	if err != OK or raw.size() != expected_len:
		return {"ok": false, "bytes": PackedByteArray(), "reason": "read_failed"}
	return {"ok": true, "bytes": raw, "reason": ""}


func _write_and_verify_bytes(path: String, data: PackedByteArray) -> bool:
	var abs_path: String = _globalize(path)
	if DirAccess.dir_exists_absolute(abs_path):
		return false
	var f: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return false
	var stored: bool = f.store_buffer(data)
	var write_err: Error = f.get_error()
	var pos_after: int = int(f.get_position())
	f.flush()
	var flush_err: Error = f.get_error()
	f.close()
	if not stored or write_err != OK or flush_err != OK or pos_after != data.size():
		return false
	var rb: Dictionary = _read_file_bytes(path)
	if not bool(rb["ok"]):
		return false
	return (rb["bytes"] as PackedByteArray) == data


func _remove_file_if_exists(path: String) -> void:
	var abs_path: String = _globalize(path)
	if DirAccess.dir_exists_absolute(abs_path):
		return
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(abs_path)


static func validate_settings(raw: Variant) -> Dictionary:
	if not (raw is Dictionary):
		return {"ok": false, "reason": "invalid_settings"}
	var st_d: Dictionary = raw
	if st_d.has("hemisphere"):
		if typeof(st_d["hemisphere"]) != TYPE_STRING or not (String(st_d["hemisphere"]) in VALID_HEMISPHERES):
			return {"ok": false, "reason": "invalid_settings"}
	if st_d.has("companion_corner"):
		if typeof(st_d["companion_corner"]) != TYPE_STRING or not (String(st_d["companion_corner"]) in VALID_COMPANION_CORNERS):
			return {"ok": false, "reason": "invalid_settings"}
	for bk in BOOL_SETTING_KEYS:
		if st_d.has(bk) and typeof(st_d[bk]) != TYPE_BOOL:
			return {"ok": false, "reason": "invalid_settings"}
	return {"ok": true, "reason": ""}


static func validate_gameplay(raw: Variant) -> Dictionary:
	if not (raw is Dictionary):
		return {"ok": false, "reason": "invalid_gameplay"}
	var gp: Dictionary = raw
	for mod_k in gp.keys():
		if typeof(mod_k) != TYPE_STRING:
			return {"ok": false, "reason": "invalid_gameplay"}
		var ks: String = String(mod_k).strip_edges()
		if ks.is_empty() or ks.length() > 64:
			return {"ok": false, "reason": "invalid_gameplay"}
		if not (gp[mod_k] is Dictionary):
			return {"ok": false, "reason": "invalid_gameplay"}
	return {"ok": true, "reason": ""}


static func _normalize_dir(dir: String) -> String:
	var s: String = dir.strip_edges()
	while s.ends_with("/") and s != "/" and s != "user://" and s != "res://":
		s = s.substr(0, s.length() - 1)
	return s


static func _is_valid_base_dir(dir: String) -> bool:
	if dir.is_empty():
		return false
	return not dir.to_utf8_buffer().has(0)


static func _join_path(dir: String, file_name: String) -> String:
	if dir.is_empty():
		return ""
	if dir.ends_with("/"):
		return dir + file_name
	return dir + "/" + file_name


static func _globalize(path: String) -> String:
	return ProjectSettings.globalize_path(path)
