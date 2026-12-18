extends RefCounted
class_name IsleSave
## Parameterized, isolated, corruption-safe world persistence for MaiValley ACNH baseline.
## Enforces:
##   - Independent schema ("mai_valley_isle") and root directory ("user://isles/")
##   - Explicit version migration chain (MIGRATIONS[v] -> v+1)
##   - Zero overwrite of corrupt primary saves (backup recovery opens read-only; explicit recovery copy)
##   - Atomic .tmp -> verify -> .bak -> rename -> readback with commit_unknown lock detection.

const SCHEMA := "mai_valley_isle"
const CURRENT_VERSION := 8
const MIN_SUPPORTED_VERSION := 1
const DEFAULT_ROOT_DIR := "user://isles"
const DEFAULT_RECOVERY_DIR := "user://recovered_isles"

var root_dir: String = DEFAULT_ROOT_DIR
var recovery_dir: String = DEFAULT_RECOVERY_DIR
var migrations: Dictionary = {} # int from_ver -> Callable(world: Dictionary) -> Dictionary

## Fault-injection hooks strictly for automated verification tests (all false in production)
var _test_fail_before_rename: bool = false
var _test_fail_after_rename_readback: bool = false


func _init(p_root_dir: String = DEFAULT_ROOT_DIR, p_recovery_dir: String = DEFAULT_RECOVERY_DIR) -> void:
	if not p_root_dir.is_empty():
		root_dir = p_root_dir.trim_suffix("/")
	if not p_recovery_dir.is_empty():
		recovery_dir = p_recovery_dir.trim_suffix("/")
	# Built-in v1 (M1) -> v2 (M2) migration
	register_migration(1, func(w: Dictionary) -> Dictionary:
		var out := w.duplicate(true)
		if out.get("modules") is Dictionary:
			var mods: Dictionary = (out["modules"] as Dictionary).duplicate(true)
			for k in ["tool_ring", "diy", "sky_gifts", "rocks_dig", "critterpedia", "museum"]:
				if not mods.has(k):
					mods[k] = {}
			# Normalize early-M1 v1 pre-checkin saves that recorded days_visited=1 / legacy default name before pre-checkin rollover pause.
			var ob_v: Variant = mods.get("onboarding", null)
			var wl_v: Variant = mods.get("wallet", null)
			var nm_v: Variant = mods.get("nook_miles", null)
			if ob_v is Dictionary and String((ob_v as Dictionary).get("phase", "")) == "checkin":
				var ob_d := ob_v as Dictionary
				var tc: Variant = ob_d.get("player_tent_cell", [-1, -1])
				var tent_unset := (tc is Array and (tc as Array).size() == 2 and int((tc as Array)[0]) == -1 and int((tc as Array)[1]) == -1)
				var miles_zero := (not (wl_v is Dictionary)) or int((wl_v as Dictionary).get("miles", 0)) == 0
				if tent_unset and miles_zero:
					if String(ob_d.get("player_name", "")) == "四叶":
						ob_d["player_name"] = "麦麦"
					if nm_v is Dictionary and (nm_v as Dictionary).get("stats", null) is Dictionary:
						var st_d := (nm_v as Dictionary)["stats"] as Dictionary
						if int(st_d.get("days_visited", 0)) == 1:
							st_d["days_visited"] = 0
			out["modules"] = mods
		return out
	)
	# Built-in v2 (M2) -> v3 (M3) migration
	register_migration(2, func(w: Dictionary) -> Dictionary:
		var out := w.duplicate(true)
		if out.get("modules") is Dictionary:
			var mods: Dictionary = (out["modules"] as Dictionary).duplicate(true)
			for k in ["mailbox", "home", "shop", "nook_stop", "turnips"]:
				if not mods.has(k):
					mods[k] = {}
			out["modules"] = mods
		return out
	)
	# Built-in v3 (M3) -> v4 (M4) migration: AI-native UGC, Villagers, Town Hall, Construction, Mystery Tours, Gateway!
	register_migration(3, func(w: Dictionary) -> Dictionary:
		var out := w.duplicate(true)
		if out.get("modules") is Dictionary:
			var mods: Dictionary = (out["modules"] as Dictionary).duplicate(true)
			for k in ["ugc_registry", "villagers", "town_hall", "construction", "mystery_tour", "resident_gateway"]:
				if not mods.has(k):
					mods[k] = {}
			var tm_v: Variant = mods.get("tile_map", null)
			if tm_v is Dictionary and (tm_v as Dictionary).get("bridges", null) is Dictionary:
				var brs := (tm_v as Dictionary)["bridges"] as Dictionary
				for bk in brs.keys():
					if brs[bk] is Dictionary:
						var bd := brs[bk] as Dictionary
						bd["span"] = clampi(int(bd.get("span", 3)), 2, 5)
						var d_raw := String(bd.get("dir", "east"))
						if d_raw == "west": bd["dir"] = "east"
						elif d_raw == "north": bd["dir"] = "south"
			out["modules"] = mods
		return out
	)
	# Built-in v4 (M4) -> v5 (M5) migration: Closet, Tailor, Designs, Diving, Weekly Visitors, Starlight & Shop T2 backfill!
	register_migration(4, func(w: Dictionary) -> Dictionary:
		var out := w.duplicate(true)
		if out.get("modules") is Dictionary:
			var mods: Dictionary = (out["modules"] as Dictionary).duplicate(true)
			for k in ["closet", "tailor", "designs", "diving", "visitors", "starlight"]:
				if not mods.has(k):
					mods[k] = {}
			var sh: Dictionary = (mods.get("shop", {}) as Dictionary).duplicate(true)
			var hw := int((mods.get("clock", {}) as Dictionary).get("high_water_day_key", -1))
			if not sh.has("t1_opened_day_key"):
				sh["t1_opened_day_key"] = hw if int(sh.get("stage", 0)) >= 1 else -1
			sh["t2_pending_day_key"] = int(sh.get("t2_pending_day_key", -1))
			mods["shop"] = sh
			var ob_v: Variant = mods.get("onboarding", null)
			if ob_v is Dictionary:
				var ob: Dictionary = (ob_v as Dictionary).duplicate(true)
				if bool(ob.get("phone_unlocked", false)):
					var apps: Array = (ob.get("unlocked_apps", []) as Array).duplicate()
					if not apps.has("designs"):
						apps.append("designs")
						ob["unlocked_apps"] = apps
				mods["onboarding"] = ob
			out["modules"] = mods
		return out
	)
	# Built-in v5 (M5) -> v6 (M6) migration: 1-5 Star Island Eval, Plaza Acoustic Concert & Home Aesthetics Assoc!
	register_migration(5, func(w: Dictionary) -> Dictionary:
		var out := w.duplicate(true)
		if out.get("modules") is Dictionary:
			var mods: Dictionary = (out["modules"] as Dictionary).duplicate(true)
			for k in ["island_eval", "concert", "home_eval"]:
				if not mods.has(k):
					mods[k] = {}
			out["modules"] = mods
		return out
	)
	# Built-in v6 (M6) -> v7 (M7) migration: Terraforming, Mendelian Flora, 2.0 Farming, Musical Gyroids & Seaside Cafe!
	register_migration(6, func(w: Dictionary) -> Dictionary:
		var out := w.duplicate(true)
		if out.get("modules") is Dictionary:
			var mods: Dictionary = (out["modules"] as Dictionary).duplicate(true)
			for k in ["terraforming", "flora_genetics", "farming", "gyroids", "cafe"]:
				if not mods.has(k):
					mods[k] = {}
			out["modules"] = mods
		return out
	)
	# Built-in v7 (M7) -> v8 (M8) migration: Year-Round 8 Seasonal Events Calendar, Derbies, Fireworks, Feasts & Countdown!
	register_migration(7, func(w: Dictionary) -> Dictionary:
		var out := w.duplicate(true)
		if out.get("modules") is Dictionary:
			var mods: Dictionary = (out["modules"] as Dictionary).duplicate(true)
			for k in ["seasonal_events"]:
				if not mods.has(k):
					mods[k] = {}
			out["modules"] = mods
		return out
	)


func register_migration(from_version: int, fn: Callable) -> void:
	migrations[from_version] = fn


func slot_dir(slot_name: String) -> String:
	return "%s/%s" % [root_dir, _sanitize_slot(slot_name)]


func primary_path(slot_name: String) -> String:
	return "%s/isle.json" % slot_dir(slot_name)


func backup_path(slot_name: String) -> String:
	return "%s/isle.json.bak" % slot_dir(slot_name)


func temp_path(slot_name: String) -> String:
	return "%s/isle.json.tmp" % slot_dir(slot_name)


func ugc_dir(slot_name: String) -> String:
	return "%s/ugc" % slot_dir(slot_name)


func ugc_blob_path(slot_name: String, bp_hash: String) -> String:
	var clean_h := bp_hash.strip_edges().to_lower()
	return "%s/%s.json" % [ugc_dir(slot_name), clean_h]


func write_blob_atomic(slot_name: String, bp_hash: String, payload: Dictionary) -> Dictionary:
	## Content-addressed write-once side file for AI-crafted UGC blueprints (keeps isle.json small & .bak safe!).
	var clean_h := bp_hash.strip_edges().to_lower()
	if clean_h.length() < 16:
		return {"ok": false, "reason": "bad_hash"}
	var dir_p := ugc_dir(slot_name)
	var mk_err := DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir_p))
	if mk_err != OK:
		return {"ok": false, "reason": "mkdir_failed"}
	var dst := ugc_blob_path(slot_name, clean_h)
	if FileAccess.file_exists(dst):
		var ex := read_blob_verified(slot_name, clean_h)
		if bool(ex.get("ok", false)):
			return {"ok": true, "already_exists": true, "path": dst}
	var canonical := _canonical_str(payload)
	if canonical.sha256_text() != clean_h:
		return {"ok": false, "reason": "hash_mismatch"}
	var tmp := "%s.tmp" % dst
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	if f == null:
		return {"ok": false, "reason": "open_failed"}
	f.store_string(canonical)
	f.flush()
	f.close()
	var ren := DirAccess.rename_absolute(ProjectSettings.globalize_path(tmp), ProjectSettings.globalize_path(dst))
	if ren != OK:
		return {"ok": false, "reason": "rename_failed"}
	var chk := read_blob_verified(slot_name, clean_h)
	if not bool(chk.get("ok", false)):
		return {"ok": false, "reason": "readback_failed"}
	return {"ok": true, "path": dst}


func read_blob_verified(slot_name: String, bp_hash: String) -> Dictionary:
	var clean_h := bp_hash.strip_edges().to_lower()
	var p := ugc_blob_path(slot_name, clean_h)
	if not FileAccess.file_exists(p):
		return {"ok": false, "reason": "missing"}
	var raw := FileAccess.get_file_as_string(p)
	var parsed: Variant = JSON.parse_string(raw)
	if not (parsed is Dictionary):
		return {"ok": false, "reason": "corrupt_json"}
	var d := parsed as Dictionary
	if _canonical_str(d).sha256_text() != clean_h:
		return {"ok": false, "reason": "hash_mismatch"}
	return {"ok": true, "data": d}


func collect_slot_ugc_hashes(slot_name: String) -> Dictionary:
	## Collects the UNION of bp_hashes referenced by BOTH valid primary AND valid backup saves so orphan sweep NEVER deletes backup/primary blueprints!
	var keep: Dictionary = {}
	for path_s in [primary_path(slot_name), backup_path(slot_name)]:
		if not FileAccess.file_exists(path_s):
			continue
		var chk := parse_and_validate_file(path_s)
		if not bool(chk.get("ok", false)):
			continue
		var w := chk.get("world", {}) as Dictionary
		var mods := w.get("modules", {}) as Dictionary
		var ugc_m := mods.get("ugc_registry", {}) as Dictionary
		var defs_d := ugc_m.get("defs", {}) as Dictionary
		for dk in defs_d.keys():
			if defs_d[dk] is Dictionary:
				var h := String((defs_d[dk] as Dictionary).get("bp_hash", "")).strip_edges().to_lower()
				if _is_sha256_hex(h):
					keep[h] = true
	return keep


static func _is_sha256_hex(s: String) -> bool:
	if s.length() != 64:
		return false
	for i in range(64):
		var c := s.unicode_at(i)
		var is_d := (c >= 48 and c <= 57)
		var is_a := (c >= 97 and c <= 102)
		if not (is_d or is_a):
			return false
	return true


func sweep_orphan_ugc_blobs(slot_name: String, keep_hashes: Dictionary) -> int:
	var dir_abs := ProjectSettings.globalize_path(ugc_dir(slot_name))
	var d := DirAccess.open(dir_abs)
	if d == null:
		return 0
	var union_keep := collect_slot_ugc_hashes(slot_name)
	for hk in keep_hashes.keys():
		var ch := String(hk).strip_edges().to_lower()
		if _is_sha256_hex(ch):
			union_keep[ch] = true
	var removed := 0
	d.list_dir_begin()
	var fn := d.get_next()
	while not fn.is_empty():
		if not d.current_is_dir() and fn.ends_with(".json"):
			var h := fn.trim_suffix(".json")
			if _is_sha256_hex(h) and not union_keep.has(h):
				if d.remove(fn) == OK:
					removed += 1
		fn = d.get_next()
	d.list_dir_end()
	return removed


static func _sanitize_slot(slot_name: String) -> String:
	var s := slot_name.strip_edges().to_lower()
	var out := ""
	for i in range(s.length()):
		var c := s.unicode_at(i)
		var ok := (c >= 97 and c <= 122) or (c >= 48 and c <= 57) or c == 95 or c == 45
		if ok:
			out += s.substr(i, 1)
	return out if not out.is_empty() else "default"


static func _canonical_str(v: Variant) -> String:
	match typeof(v):
		TYPE_NIL:
			return "null"
		TYPE_BOOL:
			return "true" if bool(v) else "false"
		TYPE_INT:
			return str(int(v))
		TYPE_FLOAT:
			var fv: float = float(v)
			if is_nan(fv) or is_inf(fv):
				return "0"
			if absf(fv - roundf(fv)) < 0.000001 and absf(fv) < 9007199254740992.0:
				return str(int(round(fv)))
			return "%.6f" % fv
		TYPE_STRING:
			return JSON.stringify(String(v))
		TYPE_ARRAY:
			var parts: PackedStringArray = PackedStringArray()
			for item in (v as Array):
				parts.append(_canonical_str(item))
			return "[" + ",".join(parts) + "]"
		TYPE_DICTIONARY:
			var d: Dictionary = v as Dictionary
			var keys: Array = d.keys()
			keys.sort_custom(func(a: Variant, b: Variant) -> bool: return String(a) < String(b))
			var kparts: PackedStringArray = PackedStringArray()
			for k in keys:
				kparts.append("%s:%s" % [JSON.stringify(String(k)), _canonical_str(d[k])])
			return "{" + ",".join(kparts) + "}"
		_:
			return JSON.stringify(str(v))


static func canonical_checksum(world_dict: Dictionary) -> String:
	return _canonical_str(world_dict).sha256_text()


static func build_envelope(world_dict: Dictionary, generation: int, version_num: int = CURRENT_VERSION) -> Dictionary:
	return {
		"schema": SCHEMA,
		"version": version_num,
		"saved_at_unix": int(Time.get_unix_time_from_system()),
		"generation": generation,
		"payload_checksum": canonical_checksum(world_dict),
		"world": world_dict,
	}


func parse_and_validate_file(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {"ok": false, "reason": "missing"}
	var f: FileAccess = FileAccess.open(path, FileAccess.READ)
	if f == null:
		return {"ok": false, "reason": "open_failed"}
	var raw_txt: String = f.get_as_text()
	f.close()
	if raw_txt.strip_edges().is_empty():
		return {"ok": false, "reason": "empty_file"}
	var parser := JSON.new()
	if parser.parse(raw_txt) != OK or not (parser.data is Dictionary):
		return {"ok": false, "reason": "corrupt_json"}
	var env: Dictionary = parser.data as Dictionary
	var sc: String = String(env.get("schema", ""))
	if sc != SCHEMA:
		return {"ok": false, "reason": "foreign_schema", "found_schema": sc}
	var ver: int = int(env.get("version", 0))
	if ver > CURRENT_VERSION:
		return {"ok": false, "reason": "future_version", "version": ver}
	if ver < MIN_SUPPORTED_VERSION:
		return {"ok": false, "reason": "unsupported_version", "version": ver}
	var world_v: Variant = env.get("world", null)
	if not (world_v is Dictionary):
		return {"ok": false, "reason": "missing_world"}
	var world_d: Dictionary = world_v as Dictionary
	var stored_cs: String = String(env.get("payload_checksum", ""))
	if stored_cs.is_empty():
		return {"ok": false, "reason": "missing_checksum"}
	var raw_gen: Variant = env.get("generation", null)
	if not (raw_gen is int or raw_gen is float):
		return {"ok": false, "reason": "invalid_generation"}
	var gen_f: float = float(raw_gen)
	if gen_f < 1.0 or gen_f != floor(gen_f):
		return {"ok": false, "reason": "invalid_generation"}
	var gen_v: int = int(gen_f)
	var actual_cs: String = canonical_checksum(world_d)
	if actual_cs != stored_cs:
		return {"ok": false, "reason": "checksum_mismatch"}
	return {
		"ok": true,
		"version": ver,
		"generation": gen_v,
		"world": world_d,
		"envelope": env,
	}


func run_migrations(world_dict: Dictionary, from_version: int) -> Dictionary:
	var cur_ver: int = from_version
	var cur_world: Dictionary = world_dict.duplicate(true)
	while cur_ver < CURRENT_VERSION:
		if not migrations.has(cur_ver):
			return {"ok": false, "reason": "missing_migration_step", "from_version": cur_ver}
		var fn: Callable = migrations[cur_ver]
		var next_v: Variant = fn.call(cur_world)
		if not (next_v is Dictionary):
			return {"ok": false, "reason": "migration_failed", "from_version": cur_ver}
		cur_world = (next_v as Dictionary).duplicate(true)
		cur_ver += 1
	return {"ok": true, "version": cur_ver, "world": cur_world}


func open_slot(slot_name: String) -> Dictionary:
	## Follows Astra's zero-overwrite load decision table strictly:
	##   - Primary valid -> normal writable open
	##   - Primary corrupt/missing & backup valid -> read-only recovery (NEVER overwrites corrupt primary!)
	##   - Both corrupt / future version / foreign schema -> refuse load & lock writes
	##   - Both missing -> ok=true, is_new=true
	var p_path := primary_path(slot_name)
	var b_path := backup_path(slot_name)
	var p_exists := FileAccess.file_exists(p_path)
	var b_exists := FileAccess.file_exists(b_path)

	if not p_exists and not b_exists:
		return {"ok": true, "is_new": true, "read_only": false, "generation": 0, "world": {}}

	var p_res: Dictionary = parse_and_validate_file(p_path) if p_exists else {"ok": false, "reason": "missing"}
	if bool(p_res.get("ok", false)):
		var mig: Dictionary = run_migrations(p_res["world"] as Dictionary, int(p_res["version"]))
		if not bool(mig.get("ok", false)):
			return {"ok": false, "read_only": true, "reason": String(mig.get("reason", "migration_failed"))}
		return {
			"ok": true,
			"is_new": false,
			"read_only": false,
			"recovered_from_backup": false,
			"migrated_from": int(p_res["version"]),
			"generation": int(p_res["generation"]),
			"world": mig["world"],
		}

	var p_reason: String = String(p_res.get("reason", "corrupt"))
	if p_reason in ["future_version", "foreign_schema", "unsupported_version"]:
		return {"ok": false, "read_only": true, "reason": p_reason, "detail": p_res}

	# Primary is missing or corrupt: inspect backup in strict READ-ONLY mode!
	if b_exists:
		var b_res: Dictionary = parse_and_validate_file(b_path)
		if bool(b_res.get("ok", false)):
			var mig_b: Dictionary = run_migrations(b_res["world"] as Dictionary, int(b_res["version"]))
			if bool(mig_b.get("ok", false)):
				return {
					"ok": true,
					"is_new": false,
					"read_only": true,
					"recovered_from_backup": true,
					"primary_error": p_reason,
					"generation": int(b_res["generation"]),
					"world": mig_b["world"],
				}

	return {
		"ok": false,
		"read_only": true,
		"reason": p_reason,
		"backup_checked": b_exists,
	}


func save_slot_atomic(slot_name: String, world_dict: Dictionary, next_generation: int, expected_prev_generation: int = -1) -> Dictionary:
	var dir_p := slot_dir(slot_name)
	var mk_err := DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir_p))
	if mk_err != OK:
		return {"ok": false, "status": "rolled_back", "reason": "mkdir_failed"}

	var p_path := primary_path(slot_name)
	var b_path := backup_path(slot_name)
	var t_path := temp_path(slot_name)

	# P0-02 Runtime primary protection: NEVER overwrite a missing/corrupted/diverged primary on disk!
	var p_exists := FileAccess.file_exists(p_path)
	if expected_prev_generation > 0 and not p_exists:
		return {"ok": false, "status": "rolled_back", "reason": "primary_missing_on_disk_refuse_overwrite"}
	if p_exists:
		if expected_prev_generation == 0:
			return {"ok": false, "status": "rolled_back", "reason": "unexpected_existing_primary_on_new_slot"}
		var old_chk: Dictionary = parse_and_validate_file(p_path)
		if not bool(old_chk.get("ok", false)):
			return {"ok": false, "status": "rolled_back", "reason": "primary_corrupted_on_disk_refuse_overwrite", "primary_error": String(old_chk.get("reason", "corrupt"))}
		if expected_prev_generation > 0 and int(old_chk.get("generation", -1)) != expected_prev_generation:
			return {"ok": false, "status": "rolled_back", "reason": "primary_generation_mismatch_on_disk"}
		# Backup existing valid primary & verify exact byte identity before touching primary!
		var old_bytes: PackedByteArray = FileAccess.get_file_as_bytes(p_path)
		if old_bytes.is_empty():
			return {"ok": false, "status": "rolled_back", "reason": "backup_read_failed"}
		var bf: FileAccess = FileAccess.open(b_path, FileAccess.WRITE)
		if bf == null:
			return {"ok": false, "status": "rolled_back", "reason": "backup_open_failed"}
		bf.store_buffer(old_bytes)
		bf.flush()
		bf.close()
		var bak_bytes: PackedByteArray = FileAccess.get_file_as_bytes(b_path)
		var bak_chk: Dictionary = parse_and_validate_file(b_path)
		if bak_bytes != old_bytes or not bool(bak_chk.get("ok", false)):
			return {"ok": false, "status": "rolled_back", "reason": "backup_verify_failed"}

	var env: Dictionary = build_envelope(world_dict, next_generation, CURRENT_VERSION)
	var expected_cs: String = String(env.get("payload_checksum", ""))
	var encoded: String = JSON.stringify(env, "", true)

	var tf: FileAccess = FileAccess.open(t_path, FileAccess.WRITE)
	if tf == null:
		return {"ok": false, "status": "rolled_back", "reason": "tmp_open_failed"}
	tf.store_string(encoded)
	tf.flush()
	tf.close()

	# Pre-rename verification of .tmp file (generation + payload_checksum exact match!)
	var tmp_check: Dictionary = parse_and_validate_file(t_path)
	var tmp_env: Dictionary = tmp_check.get("envelope", {}) as Dictionary
	if _test_fail_before_rename or not bool(tmp_check.get("ok", false)) or int(tmp_check.get("generation", -1)) != next_generation or String(tmp_env.get("payload_checksum", "")) != expected_cs:
		return {"ok": false, "status": "rolled_back", "reason": "tmp_verify_failed"}

	var abs_t := ProjectSettings.globalize_path(t_path)
	var abs_p := ProjectSettings.globalize_path(p_path)
	var ren_err := DirAccess.rename_absolute(abs_t, abs_p)
	if ren_err != OK:
		return {"ok": false, "status": "rolled_back", "reason": "rename_failed", "err": ren_err}

	# Post-rename readback confirmation (generation + payload_checksum exact match -> else commit_unknown!)
	var rb_check: Dictionary = parse_and_validate_file(p_path)
	var rb_env: Dictionary = rb_check.get("envelope", {}) as Dictionary
	if _test_fail_after_rename_readback or not bool(rb_check.get("ok", false)) or int(rb_check.get("generation", -1)) != next_generation or String(rb_env.get("payload_checksum", "")) != expected_cs:
		return {"ok": false, "status": "commit_unknown", "reason": "readback_failed_after_replace"}

	return {"ok": true, "status": "committed", "generation": next_generation, "path": p_path}


func create_recovery_copy(source_slot: String, world_dict: Dictionary, recovery_id: String = "") -> Dictionary:
	var rid := recovery_id if not recovery_id.is_empty() else ("%s_%d" % [_sanitize_slot(source_slot), int(Time.get_unix_time_from_system())])
	var rec_store: Variant = get_script().new(recovery_dir, recovery_dir)
	return rec_store.save_slot_atomic(rid, world_dict, 1)
