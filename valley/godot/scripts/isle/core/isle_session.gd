extends RefCounted
class_name IsleSession
## Single authoritative transactional session for MaiValley ACNH baseline.
## Guarantees:
##   - One write gate: commit_op(...)
##   - Nested transactions share root rollback_only flag (inner failure can NEVER be swallowed)
##   - Persisted monotonic next_seq ID allocator (deleted IDs never recycled)
##   - Request-ID deduplication + request_id_conflict detection
##   - Read-only & commit_unknown write locks + guest/mystery-island mutation prohibition.

const IsleSaveScript = preload("res://scripts/isle/core/isle_save.gd")
const IsleEventBusScript = preload("res://scripts/isle/core/isle_event_bus.gd")

const MAX_RECEIPTS := 256
const MAX_DEFERRED_WINDOW_SEC := 10
const IDLE_DEFERRED_FLUSH_SEC := 3

signal world_imported()
signal world_rolled_back()

var store: IsleSaveScript
var event_bus: IsleEventBusScript
var slot_name: String = "default"
var world_id: String = ""
var world_seed: int = 20260501
var world_revision: int = 0
var save_generation: int = 0
var last_saved_at_unix: int = 0
var recovered_from_backup: bool = false
var primary_error_reason: String = ""
var next_seq: int = 1
var read_only: bool = false
var commit_unknown_locked: bool = false
var hosting_home := false
var is_ephemeral_scene: bool = false # true on guest:// or mystery island tours
var volatile_mode: bool = false
var dirty_unflushed: bool = false
var first_dirty_unix: int = 0
var last_dirty_unix: int = 0

var _modules: Dictionary = {} # key -> Object (export_state / import_state / optional validate_state)
var _module_order: Array[String] = []
var _receipts: Dictionary = {} # request_id -> {args_hash, result, revision}
var _receipt_order: Array[String] = []

var _tx_depth: int = 0
var _tx_rollback_only: bool = false
var _tx_root_snapshot: Dictionary = {}
var _tx_ephemeral_snapshot: Dictionary = {}
var _tx_scoped_all: bool = true
var _tx_scoped_modules: Dictionary = {}
var _tx_pending_receipts: Array[Dictionary] = []
var _tx_receipts_backup: Dictionary = {}
var _tx_receipt_order_backup: Array[String] = []
var _tx_receipts_mutated: bool = false
var _ephemeral_modules: Dictionary = {} # key -> {export: Callable, import: Callable} (in-memory rollback only!)


func _init(p_store: IsleSaveScript = null, p_bus: IsleEventBusScript = null) -> void:
	store = p_store if p_store != null else IsleSaveScript.new()
	event_bus = p_bus


func register_module(key: String, mod: Object) -> void:
	if key.is_empty() or mod == null:
		return
	if not _modules.has(key):
		_module_order.append(key)
	_modules[key] = mod


func get_module(key: String) -> Object:
	return _modules.get(key, null) as Object


func is_in_transaction() -> bool:
	return _tx_depth > 0


func alloc_id(prefix: String = "id") -> String:
	var seq := next_seq
	next_seq += 1
	return "%s_%06d" % [prefix, seq]


func open_or_create(p_slot: String, p_seed: int = 20260501) -> Dictionary:
	slot_name = p_slot
	commit_unknown_locked = false
	read_only = false
	recovered_from_backup = false
	primary_error_reason = ""
	last_saved_at_unix = 0
	if volatile_mode:
		_init_fresh_world(p_seed)
		return {"ok": true, "is_new": true, "read_only": false, "volatile": true}

	var res: Dictionary = store.open_slot(slot_name)
	if not bool(res.get("ok", false)):
		read_only = true
		primary_error_reason = String(res.get("reason", "corrupt"))
		return res
	if bool(res.get("is_new", false)):
		# Defer disk write until the caller's first real atomic commit_op (eliminates half-initialized save window!)
		_init_fresh_world(p_seed)
		return {"ok": true, "is_new": true, "read_only": false}

	# P0-01 Strict existing-save integrity gate: require EVERY registered module dictionary present + valid!
	var world_d: Dictionary = res["world"] as Dictionary
	var mods_v: Variant = world_d.get("modules", null)
	if not (mods_v is Dictionary):
		read_only = true
		return {"ok": false, "read_only": true, "reason": "corrupt_missing_modules_container"}
	var mods_d := mods_v as Dictionary
	for k in _module_order:
		if not mods_d.has(k) or not (mods_d[k] is Dictionary):
			read_only = true
			return {"ok": false, "read_only": true, "reason": "corrupt_missing_module", "module": k}

	read_only = bool(res.get("read_only", false))
	recovered_from_backup = bool(res.get("recovered_from_backup", false))
	primary_error_reason = String(res.get("primary_error", ""))
	save_generation = int(res.get("generation", 0))
	last_saved_at_unix = int(res.get("saved_at_unix", 0))
	# S1-P0-04: Validate loaded state BEFORE emitting world_imported or exposing corrupt modules!
	var receipt_error := _load_receipts(world_d)
	if not receipt_error.is_empty():
		read_only = true
		primary_error_reason = receipt_error
		return {"ok": false, "read_only": true, "reason": receipt_error}
	_import_world_dict_internal(world_d, false)
	var val_errs := validate_all_modules()
	if not val_errs.is_empty():
		_init_fresh_world(p_seed)
		read_only = true
		primary_error_reason = "corrupt_module_validation_failed"
		return {"ok": false, "read_only": true, "reason": "corrupt_module_validation_failed", "errors": val_errs}
	world_imported.emit()
	if not read_only:
		store.set_last_active_slot(slot_name)
	return res


static func _call_reset_fresh_on(obj: Object, p_seed: int) -> bool:
	if obj == null or not obj.has_method("reset_fresh"):
		return false
	var min_args := -1
	var max_args := -1
	for md_v in obj.get_method_list():
		if md_v is Dictionary and String((md_v as Dictionary).get("name", "")) == "reset_fresh":
			var args_arr: Array = (md_v as Dictionary).get("args", []) as Array
			var def_arr: Array = (md_v as Dictionary).get("default_args", []) as Array
			max_args = args_arr.size()
			min_args = max_args - def_arr.size()
			break
	if max_args == 0:
		obj.call("reset_fresh")
		return true
	if max_args >= 1 and min_args <= 1:
		obj.call("reset_fresh", p_seed)
		return true
	return false


func _reset_module_fresh(m: Object, p_seed: int) -> void:
	if m == null:
		return
	if _call_reset_fresh_on(m, p_seed):
		return
	# Support _ModuleAdapter wrappers that expose `target` without forwarding `reset_fresh`
	var inner: Variant = m.get("target")
	if inner is Object and _call_reset_fresh_on(inner as Object, p_seed):
		return
	if m.has_method("clear"):
		m.call("clear")
		return
	if m.has_method("reset_for_slot_change"):
		m.call("reset_for_slot_change", slot_name)
		return
	if m.has_method("import_state"):
		m.call("import_state", {})


func _init_fresh_world(p_seed: int) -> void:
	world_seed = p_seed if p_seed != 0 else 20260501
	world_id = "isle_%s_%d" % [slot_name, world_seed]
	world_revision = 0
	save_generation = 0
	next_seq = 1
	dirty_unflushed = false
	first_dirty_unix = 0
	last_dirty_unix = 0
	_receipts.clear()
	_receipt_order.clear()
	for k in _module_order:
		_reset_module_fresh(_modules[k] as Object, world_seed)


func export_world_dict() -> Dictionary:
	## S1-P0-11: Every registered module's export_state() already returns an owned snapshot; skip redundant outer .duplicate(true).
	var mods_d: Dictionary = {}
	for k in _module_order:
		var m: Object = _modules[k]
		if m != null and m.has_method("export_state"):
			mods_d[k] = m.call("export_state") as Dictionary
	return {
		"world_schema": IsleSaveScript.SCHEMA,
		"world_id": world_id,
		"world_seed": world_seed,
		"world_revision": world_revision,
		"next_seq": next_seq,
		"receipts": _receipts.duplicate(true),
		"receipt_order": _receipt_order.duplicate(),
		"modules": mods_d,
	}


func _snapshot_tx_state(module_keys: Array[String]) -> Dictionary:
	## Lightweight pre-transaction snapshot: exports only the requested module slice and skips cloning _receipts
	## (receipts are buffered in _tx_pending_receipts and never mutated during fn execution).
	var mods_d: Dictionary = {}
	for k in module_keys:
		var m: Object = _modules.get(k, null) as Object
		if m != null and m.has_method("export_state"):
			mods_d[k] = m.call("export_state") as Dictionary
	return {
		"world_id": world_id,
		"world_seed": world_seed,
		"world_revision": world_revision,
		"next_seq": next_seq,
		"modules": mods_d,
	}


func _expand_tx_snapshot(touched_modules: PackedStringArray) -> void:
	if _tx_scoped_all:
		return
	var mods_d: Dictionary = _tx_root_snapshot.get("modules", {}) as Dictionary
	if touched_modules.is_empty():
		for k in _module_order:
			if not _tx_scoped_modules.has(k):
				var m: Object = _modules[k]
				if m != null and m.has_method("export_state"):
					mods_d[k] = m.call("export_state") as Dictionary
				_tx_scoped_modules[k] = true
		_tx_scoped_all = true
	else:
		for k in touched_modules:
			if _modules.has(k) and not _tx_scoped_modules.has(k):
				var m: Object = _modules[k]
				if m != null and m.has_method("export_state"):
					mods_d[k] = m.call("export_state") as Dictionary
				_tx_scoped_modules[k] = true
	_tx_root_snapshot["modules"] = mods_d


func _load_receipts(world_d: Dictionary) -> String:
	var entries: Variant = world_d.get("receipts", {})
	var order: Variant = world_d.get("receipt_order", [])
	if not entries is Dictionary:
		return "corrupt_receipts"
	var rank := {}
	var stale := 0
	var duplicates := 0
	if order is Array:
		for id in order:
			if not entries.has(id):
				stale += 1
			elif rank.has(id):
				duplicates += 1
			else:
				rank[id] = rank.size()
	var indexed := rank.size()
	var missing: int = entries.size() - indexed
	var revisions := {}
	var uncertain := 0
	var current := int(world_d.get("world_revision", 0))
	for id in entries:
		var rec: Variant = entries[id]
		if not id is String or id.is_empty() or not rec is Dictionary or not rec.get("result") is Dictionary or not rec.get("args_hash") is String:
			return "corrupt_receipt_entry"
		if not rank.has(id):
			rank[id] = rank.size()
		var rev: Variant = rec.get("revision", rec.result.get("revision"))
		if (rev is int or rev is float) and rev > 0 and rev <= current and int(rev) == rev:
			revisions[id] = int(rev)
		else:
			uncertain += 1
			revisions[id] = current + 1

	var ids: Array[String] = []
	ids.assign(rank.keys())
	var overflow := maxi(0, ids.size() - MAX_RECEIPTS)
	if not order is Array or missing + duplicates + stale + overflow > 0:
		# Nested requests share a revision. Keep the recorded order within each group
		# and retain undated entries after known commits so they still deduplicate.
		ids.sort_custom(func(a: String, b: String) -> bool:
			return rank[a] < rank[b] if revisions[a] == revisions[b] else revisions[a] < revisions[b]
		)
		push_warning("receipt_order_drift slot=%s missing=%d duplicate=%d stale=%d overflow=%d undated=%d" % [slot_name, missing, duplicates, stale, overflow, uncertain])
		if overflow > 0:
			var cutoff: int = revisions[ids[overflow]]
			var tied_missing: bool = revisions[ids[overflow - 1]] == cutoff and ids.any(func(id: String) -> bool:
				return rank[id] >= indexed and revisions[id] == cutoff
			)
			if uncertain > MAX_RECEIPTS or tied_missing:
				return "ambiguous_receipt_eviction"
			ids = ids.slice(overflow)
	_receipts = {}
	_receipt_order = ids
	for id in ids:
		_receipts[id] = entries[id].duplicate(true)
	return ""


func _import_world_dict_internal(world_d: Dictionary, emit_imported: bool = true, skip_dup: bool = false, scoped_keys: Array[String] = []) -> void:
	world_id = String(world_d.get("world_id", "isle_%s" % slot_name))
	world_seed = int(world_d.get("world_seed", 20260501))
	world_revision = int(world_d.get("world_revision", 0))
	next_seq = maxi(1, int(world_d.get("next_seq", 1)))
	var mods_v: Variant = world_d.get("modules", {})
	var mods_d: Dictionary = mods_v as Dictionary if (mods_v is Dictionary) else {}
	var target_keys: Array[String] = _module_order if scoped_keys.is_empty() else scoped_keys
	for k in target_keys:
		var m: Object = _modules.get(k, null) as Object
		if m != null and m.has_method("import_state"):
			var sub_v: Variant = mods_d.get(k, {})
			var sub: Dictionary = sub_v as Dictionary if (sub_v is Dictionary) else {}
			m.call("import_state", sub if skip_dup else sub.duplicate(true))
	if emit_imported:
		world_imported.emit()


func import_world_dict(world_d: Dictionary) -> void:
	var receipt_error := _load_receipts(world_d)
	if not receipt_error.is_empty():
		push_error("Session import rejected slot=%s reason=%s" % [slot_name, receipt_error])
		return
	_import_world_dict_internal(world_d, true)


func validate_all_modules() -> Array[String]:
	var errs: Array[String] = []
	if next_seq < 1:
		errs.append("invalid_next_seq")
	for k in _module_order:
		var m: Object = _modules[k]
		if m != null and m.has_method("validate_state"):
			var sub_errs: Variant = m.call("validate_state")
			if sub_errs is Array:
				for e in (sub_errs as Array):
					errs.append("%s:%s" % [k, String(e)])
	return errs


func _persist_current_world() -> Dictionary:
	if volatile_mode:
		save_generation += 1
		last_saved_at_unix = int(Time.get_unix_time_from_system())
		return {"ok": true, "status": "committed", "generation": save_generation}
	var next_gen := save_generation + 1
	var w_dict := export_world_dict()
	var sres: Dictionary = store.save_slot_atomic(slot_name, w_dict, next_gen, save_generation)
	if bool(sres.get("ok", false)):
		save_generation = next_gen
		last_saved_at_unix = int(sres.get("saved_at_unix", int(Time.get_unix_time_from_system())))
		dirty_unflushed = false
		if OS.has_feature("web"):
			JavaScriptBridge.eval("window._mvDeferredDirty = false", true)
		first_dirty_unix = 0
		last_dirty_unix = 0
		if next_gen == 1:
			store.set_last_active_slot(slot_name)
	elif String(sres.get("status", "")) == "commit_unknown":
		commit_unknown_locked = true
		read_only = true
		if OS.has_feature("web"):
			JavaScriptBridge.eval("window._mvDeferredDirty = true", true)
	elif String(sres.get("reason", "")) in ["primary_corrupted_on_disk_refuse_overwrite", "primary_generation_mismatch_on_disk", "primary_changed_on_disk", "primary_missing_on_disk_refuse_overwrite"]:
		read_only = true
	return sres


func _record_receipt(request_id: String, args_hash: String, result: Dictionary) -> void:
	if request_id.is_empty():
		return
	if not _receipts.has(request_id):
		_receipt_order.append(request_id)
	_receipts[request_id] = {
		"args_hash": args_hash,
		"result": result.duplicate(true),
		"revision": world_revision,
	}
	while _receipt_order.size() > MAX_RECEIPTS:
		var oldest: String = _receipt_order.pop_front()
		_receipts.erase(oldest)


func register_ephemeral_module(key: String, export_fn: Callable, import_fn: Callable) -> void:
	## Registers an in-memory transactional participant (e.g. Mystery Island tour_map).
	## Snapshotted & restored atomically on commit_op rollback, NEVER persisted to isle.json!
	_ephemeral_modules[key] = {"export": export_fn, "import": import_fn}


func _snapshot_ephemeral_modules() -> Dictionary:
	var out: Dictionary = {}
	for k in _ephemeral_modules.keys():
		var pair := _ephemeral_modules[k] as Dictionary
		var fn: Callable = pair["export"] as Callable
		if fn.is_valid():
			out[k] = fn.call()
	return out


func _restore_ephemeral_modules(snap: Dictionary) -> void:
	for k in _ephemeral_modules.keys():
		if snap.has(k):
			var pair := _ephemeral_modules[k] as Dictionary
			var fn: Callable = pair["import"] as Callable
			if fn.is_valid():
				fn.call(snap[k])


static func _compute_request_args_hash(actor_id: String, op_name: String, request_args: Dictionary) -> String:
	## Canonical SHA-256 normalizing int/float (e.g. 1 vs 1.0) so JSON round-trips never trigger false request_id_conflict.
	return IsleSaveScript.canonical_checksum({"actor": actor_id, "op": op_name, "args": request_args})


func _find_receipt_entry(request_id: String) -> Dictionary:
	if request_id.is_empty():
		return {}
	if _receipts.has(request_id):
		return _receipts[request_id] as Dictionary
	for pr in _tx_pending_receipts:
		if String(pr.get("request_id", "")) == request_id:
			return pr
	return {}


func lookup_receipt(actor_id: String, op_name: String, request_id: String, request_args: Dictionary = {}) -> Dictionary:
	## Checks persisted & in-flight transactional receipts BEFORE mutable pre-checks (guarantees post-reboot idempotent replay!).
	if request_id.is_empty():
		return {"found": false}
	var rec := _find_receipt_entry(request_id)
	if rec.is_empty():
		return {"found": false}
	var args_hash := _compute_request_args_hash(actor_id, op_name, request_args)
	if String(rec.get("args_hash", "")) != args_hash:
		return {"found": true, "conflict": true, "reason": "request_id_conflict"}
	var replay: Dictionary = (rec.get("result", {}) as Dictionary).duplicate(true)
	replay["replayed"] = true
	return {"found": true, "conflict": false, "result": replay}


func mark_dirty(now_u: int = -1) -> void:
	if now_u < 0:
		now_u = int(Time.get_unix_time_from_system())
	if not dirty_unflushed:
		first_dirty_unix = now_u
		if OS.has_feature("web"):
			JavaScriptBridge.eval("window._mvDeferredDirty = true", true)
	dirty_unflushed = true
	last_dirty_unix = now_u


func should_flush_deferred(now_unix: int = -1) -> bool:
	if not dirty_unflushed or volatile_mode or read_only or is_ephemeral_scene or commit_unknown_locked:
		return false
	var now_u := now_unix if now_unix >= 0 else int(Time.get_unix_time_from_system())
	if first_dirty_unix > 0 and (now_u - first_dirty_unix) >= MAX_DEFERRED_WINDOW_SEC:
		return true
	if last_dirty_unix > 0 and (now_u - last_dirty_unix) >= IDLE_DEFERRED_FLUSH_SEC:
		return true
	return false


func flush_pending_save(force: bool = false, reason: String = "autosave_flush") -> Dictionary:
	## Persists coalesced in-memory deferred mutations atomically to disk when dirty (or forced).
	if commit_unknown_locked:
		return {"ok": false, "flushed": false, "status": "commit_unknown", "reason": "commit_unknown_write_locked"}
	if volatile_mode:
		dirty_unflushed = false
		first_dirty_unix = 0
		last_dirty_unix = 0
		return {"ok": true, "flushed": false}
	# S1-P0-03: NEVER wipe dirty_unflushed under read_only or is_ephemeral_scene!
	if read_only or is_ephemeral_scene:
		if dirty_unflushed or force:
			return {
				"ok": false,
				"flushed": false,
				"status": "blocked",
				"reason": "dirty_state_blocked",
				"detail": "read_only_session" if read_only else "ephemeral_scene_read_only",
			}
		return {"ok": true, "flushed": false}
	if not dirty_unflushed and not force:
		return {"ok": true, "flushed": false}
	var save_res := _persist_current_world()
	if not bool(save_res.get("ok", false)):
		return {
			"ok": false,
			"flushed": false,
			"status": String(save_res.get("status", "failed")),
			"reason": String(save_res.get("reason", "save_failed")),
		}
	dirty_unflushed = false
	first_dirty_unix = 0
	last_dirty_unix = 0
	if event_bus != null:
		event_bus.transaction_committed.emit(reason, world_revision)
		event_bus.transaction_applied.emit(reason, world_revision, true)
	return {"ok": true, "flushed": true, "generation": save_generation}


func _clear_tx_state() -> void:
	_tx_root_snapshot = {}
	_tx_ephemeral_snapshot = {}
	_tx_scoped_all = true
	_tx_scoped_modules.clear()
	_tx_pending_receipts.clear()
	_tx_receipts_backup = {}
	_tx_receipt_order_backup = []
	_tx_receipts_mutated = false
	_tx_rollback_only = false


func _rollback_root_tx() -> void:
	## S1-P0-04 & S1-P0-11: Restore persisted (scoped or full, without redundant dup) & ephemeral modules
	## AND clear all _tx_* state BEFORE emitting world_rolled_back!
	var snap := _tx_root_snapshot
	var eph := _tx_ephemeral_snapshot
	var restore_keys: Array[String] = []
	if not _tx_scoped_all:
		for sk in _tx_scoped_modules.keys():
			restore_keys.append(String(sk))
	if _tx_receipts_mutated:
		_receipts = _tx_receipts_backup
		_receipt_order = _tx_receipt_order_backup
	_clear_tx_state()
	_import_world_dict_internal(snap, false, true, restore_keys)
	_restore_ephemeral_modules(eph)
	world_rolled_back.emit()


func commit_op(actor_id: String, op_name: String, fn: Callable, request_id: String = "", request_args: Dictionary = {}, defer_disk_write: bool = false, touched_modules: PackedStringArray = PackedStringArray()) -> Dictionary:
	if commit_unknown_locked:
		return {"ok": false, "status": "commit_unknown", "reason": "commit_unknown_write_locked"}
	if read_only:
		return {"ok": false, "status": "rejected", "reason": "read_only_session"}
	if hosting_home and (op_name.begins_with("terraform") or op_name.begins_with("relocate_") or op_name in ["toggle_terraform_helmet","renovation_start","house_renovation_deliver","pay_relocation","outdoor_decor_history"]):
		return {"ok":false,"reason":"home_construction_paused"}
	if is_ephemeral_scene:
		return {"ok": false, "status": "rejected", "reason": "ephemeral_scene_read_only"}

	var args_hash := ""
	if not request_id.is_empty():
		args_hash = _compute_request_args_hash(actor_id, op_name, request_args)
		var rec := _find_receipt_entry(request_id)
		if not rec.is_empty():
			if String(rec.get("args_hash", "")) != args_hash:
				return {"ok": false, "status": "rejected", "reason": "request_id_conflict"}
			var replay: Dictionary = (rec.get("result", {}) as Dictionary).duplicate(true)
			replay["replayed"] = true
			return replay

	var is_root := (_tx_depth == 0)
	if is_root:
		_tx_pending_receipts.clear()
		_tx_receipts_backup = {}
		_tx_receipt_order_backup = []
		_tx_receipts_mutated = false
		_tx_rollback_only = false
		_tx_scoped_modules.clear()
		if touched_modules.is_empty():
			_tx_scoped_all = true
			_tx_root_snapshot = _snapshot_tx_state(_module_order)
		else:
			_tx_scoped_all = false
			var slice_keys: Array[String] = []
			for tk in touched_modules:
				if _modules.has(tk) and not _tx_scoped_modules.has(tk):
					_tx_scoped_modules[tk] = true
					slice_keys.append(tk)
			_tx_root_snapshot = _snapshot_tx_state(slice_keys)
		_tx_ephemeral_snapshot = _snapshot_ephemeral_modules()
	else:
		_expand_tx_snapshot(touched_modules)

	_tx_depth += 1
	var raw_res: Variant = fn.call()
	_tx_depth -= 1

	var res: Dictionary = raw_res as Dictionary if (raw_res is Dictionary) else {"ok": false, "reason": "invalid_op_return"}
	var op_ok: bool = bool(res.get("ok", false))
	if not op_ok:
		_tx_rollback_only = true

	if not is_root:
		# Nested operation: buffer receipt for root commit; propagate failure flag up to root
		if op_ok:
			if not request_id.is_empty():
				_tx_pending_receipts.append({
					"request_id": request_id,
					"args_hash": args_hash,
					"result": res.duplicate(true),
				})
		else:
			res["status"] = String(res.get("status", "rejected"))
		return res

	# Root transaction finalization
	if _tx_rollback_only or not op_ok:
		var was_nested_rb := op_ok and _tx_rollback_only
		_rollback_root_tx()
		var fail_out: Dictionary = res.duplicate(true)
		fail_out["ok"] = false
		fail_out["status"] = "rolled_back"
		if was_nested_rb:
			fail_out["reason"] = "nested_transaction_rollback_only"
		return fail_out

	var val_errs := validate_all_modules()
	if not val_errs.is_empty():
		_rollback_root_tx()
		return {"ok": false, "status": "rolled_back", "reason": "validation_failed", "errors": val_errs}

	world_revision += 1
	res["revision"] = world_revision
	res["status"] = "committed"
	var has_nested_receipts := not _tx_pending_receipts.is_empty()
	if has_nested_receipts or not request_id.is_empty():
		_tx_receipts_backup = _receipts.duplicate(true)
		_tx_receipt_order_backup = _receipt_order.duplicate()
		_tx_receipts_mutated = true
		for pr in _tx_pending_receipts:
			var pr_res: Dictionary = (pr["result"] as Dictionary).duplicate(true)
			pr_res["revision"] = world_revision
			pr_res["status"] = "committed"
			_record_receipt(String(pr["request_id"]), String(pr["args_hash"]), pr_res)
		_record_receipt(request_id, args_hash, res)

	var now_u := int(Time.get_unix_time_from_system())
	var defer_window_expired := dirty_unflushed and first_dirty_unix > 0 and (now_u - first_dirty_unix) >= MAX_DEFERRED_WINDOW_SEC
	var can_defer := defer_disk_write and request_id.is_empty() and (not has_nested_receipts) and save_generation > 0 and not volatile_mode and not defer_window_expired
	if can_defer:
		mark_dirty(now_u)
		res["status"] = "committed_deferred"
		res["persisted_to_disk"] = false
		_clear_tx_state()
		if event_bus != null:
			event_bus.transaction_applied.emit(op_name, world_revision, false)
		return res

	var save_res := _persist_current_world()
	if not bool(save_res.get("ok", false)):
		var st := String(save_res.get("status", "rolled_back"))
		if st != "commit_unknown":
			_rollback_root_tx()
		else:
			_clear_tx_state()
		return {
			"ok": false,
			"status": st,
			"reason": String(save_res.get("reason", "save_failed")),
		}

	dirty_unflushed = false
	first_dirty_unix = 0
	last_dirty_unix = 0
	res["persisted_to_disk"] = true
	_clear_tx_state()
	if event_bus != null:
		event_bus.transaction_committed.emit(op_name, world_revision)
		event_bus.transaction_applied.emit(op_name, world_revision, true)
	return res
