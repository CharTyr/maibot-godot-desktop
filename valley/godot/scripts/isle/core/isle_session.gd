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

signal world_imported()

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
var is_ephemeral_scene: bool = false # true on guest:// or mystery island tours
var volatile_mode: bool = false
var dirty_unflushed: bool = false
var last_dirty_unix: int = 0

var _modules: Dictionary = {} # key -> Object (export_state / import_state / optional validate_state)
var _module_order: Array[String] = []
var _receipts: Dictionary = {} # request_id -> {args_hash, result, revision}
var _receipt_order: Array[String] = []

var _tx_depth: int = 0
var _tx_rollback_only: bool = false
var _tx_root_snapshot: Dictionary = {}
var _tx_ephemeral_snapshot: Dictionary = {}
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
	import_world_dict(world_d)
	var val_errs := validate_all_modules()
	if not val_errs.is_empty():
		read_only = true
		return {"ok": false, "read_only": true, "reason": "corrupt_module_validation_failed", "errors": val_errs}
	store.set_last_active_slot(slot_name)
	return res


func _init_fresh_world(p_seed: int) -> void:
	world_seed = p_seed if p_seed != 0 else 20260501
	world_id = "isle_%s_%d" % [slot_name, world_seed]
	world_revision = 0
	save_generation = 0
	next_seq = 1
	dirty_unflushed = false
	last_dirty_unix = 0
	_receipts.clear()
	_receipt_order.clear()
	for k in _module_order:
		var m: Object = _modules[k]
		if m != null and m.has_method("reset_fresh"):
			m.call("reset_fresh", world_seed)


func export_world_dict() -> Dictionary:
	var mods_d: Dictionary = {}
	for k in _module_order:
		var m: Object = _modules[k]
		if m != null and m.has_method("export_state"):
			mods_d[k] = (m.call("export_state") as Dictionary).duplicate(true)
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


func import_world_dict(world_d: Dictionary) -> void:
	world_id = String(world_d.get("world_id", "isle_%s" % slot_name))
	world_seed = int(world_d.get("world_seed", 20260501))
	world_revision = int(world_d.get("world_revision", 0))
	next_seq = maxi(1, int(world_d.get("next_seq", 1)))
	_receipts = (world_d.get("receipts", {}) as Dictionary).duplicate(true) if (world_d.get("receipts") is Dictionary) else {}
	_receipt_order.clear()
	var ro_v: Variant = world_d.get("receipt_order", [])
	for r_id in (ro_v as Array if ro_v is Array else []):
		_receipt_order.append(String(r_id))
	var mods_d: Dictionary = world_d.get("modules", {}) as Dictionary if (world_d.get("modules") is Dictionary) else {}
	for k in _module_order:
		var m: Object = _modules[k]
		if m != null and m.has_method("import_state"):
			var sub: Dictionary = mods_d.get(k, {}) as Dictionary if (mods_d.get(k) is Dictionary) else {}
			m.call("import_state", sub.duplicate(true))
	world_imported.emit()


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
		if next_gen == 1:
			store.set_last_active_slot(slot_name)
	elif String(sres.get("status", "")) == "commit_unknown":
		commit_unknown_locked = true
		read_only = true
	elif String(sres.get("reason", "")) in ["primary_corrupted_on_disk_refuse_overwrite", "primary_generation_mismatch_on_disk", "primary_missing_on_disk_refuse_overwrite"]:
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


func lookup_receipt(actor_id: String, op_name: String, request_id: String, request_args: Dictionary = {}) -> Dictionary:
	## Checks persisted transactional receipts BEFORE mutable pre-checks (guarantees post-reboot idempotent replay!).
	if request_id.is_empty() or not _receipts.has(request_id):
		return {"found": false}
	var args_hash := JSON.stringify({"actor": actor_id, "op": op_name, "args": request_args}, "", true).sha256_text()
	var rec: Dictionary = _receipts[request_id] as Dictionary
	if String(rec.get("args_hash", "")) != args_hash:
		return {"found": true, "conflict": true, "reason": "request_id_conflict"}
	var replay: Dictionary = (rec.get("result", {}) as Dictionary).duplicate(true)
	replay["replayed"] = true
	return {"found": true, "conflict": false, "result": replay}


func flush_pending_save(force: bool = false, reason: String = "autosave_flush") -> Dictionary:
	## Persists coalesced in-memory deferred mutations atomically to disk when dirty (or forced).
	if commit_unknown_locked:
		return {"ok": false, "flushed": false, "status": "commit_unknown", "reason": "commit_unknown_write_locked"}
	if read_only or is_ephemeral_scene or volatile_mode:
		dirty_unflushed = false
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
	if event_bus != null:
		event_bus.transaction_committed.emit(reason, world_revision)
	return {"ok": true, "flushed": true, "generation": save_generation}


func commit_op(actor_id: String, op_name: String, fn: Callable, request_id: String = "", request_args: Dictionary = {}, defer_disk_write: bool = false) -> Dictionary:
	if commit_unknown_locked:
		return {"ok": false, "status": "commit_unknown", "reason": "commit_unknown_write_locked"}
	if read_only:
		return {"ok": false, "status": "rejected", "reason": "read_only_session"}
	if is_ephemeral_scene:
		return {"ok": false, "status": "rejected", "reason": "ephemeral_scene_read_only"}

	var args_hash := ""
	if not request_id.is_empty():
		args_hash = JSON.stringify({"actor": actor_id, "op": op_name, "args": request_args}, "", true).sha256_text()
		if _receipts.has(request_id):
			var rec: Dictionary = _receipts[request_id] as Dictionary
			if String(rec.get("args_hash", "")) != args_hash:
				return {"ok": false, "status": "rejected", "reason": "request_id_conflict"}
			var replay: Dictionary = (rec.get("result", {}) as Dictionary).duplicate(true)
			replay["replayed"] = true
			return replay

	var is_root := (_tx_depth == 0)
	if is_root:
		_tx_root_snapshot = export_world_dict()
		_tx_ephemeral_snapshot = _snapshot_ephemeral_modules()
		_tx_rollback_only = false

	_tx_depth += 1
	var raw_res: Variant = fn.call()
	_tx_depth -= 1

	var res: Dictionary = raw_res as Dictionary if (raw_res is Dictionary) else {"ok": false, "reason": "invalid_op_return"}
	var op_ok: bool = bool(res.get("ok", false))
	if not op_ok:
		_tx_rollback_only = true

	if not is_root:
		# Nested operation: do not persist yet; propagate failure flag up to root
		if not op_ok:
			res["status"] = String(res.get("status", "rejected"))
		return res

	# Root transaction finalization
	if _tx_rollback_only or not op_ok:
		import_world_dict(_tx_root_snapshot)
		_restore_ephemeral_modules(_tx_ephemeral_snapshot)
		_tx_root_snapshot = {}
		_tx_ephemeral_snapshot = {}
		var fail_out: Dictionary = res.duplicate(true)
		fail_out["ok"] = false
		fail_out["status"] = "rolled_back"
		if op_ok and _tx_rollback_only:
			fail_out["reason"] = "nested_transaction_rollback_only"
		_tx_rollback_only = false
		return fail_out

	var val_errs := validate_all_modules()
	if not val_errs.is_empty():
		import_world_dict(_tx_root_snapshot)
		_restore_ephemeral_modules(_tx_ephemeral_snapshot)
		_tx_root_snapshot = {}
		_tx_ephemeral_snapshot = {}
		_tx_rollback_only = false
		return {"ok": false, "status": "rolled_back", "reason": "validation_failed", "errors": val_errs}

	world_revision += 1
	res["revision"] = world_revision
	res["status"] = "committed"
	_record_receipt(request_id, args_hash, res)

	var can_defer := defer_disk_write and request_id.is_empty() and save_generation > 0 and not volatile_mode
	if can_defer:
		dirty_unflushed = true
		last_dirty_unix = int(Time.get_unix_time_from_system())
		res["status"] = "committed_deferred"
		_tx_root_snapshot = {}
		_tx_ephemeral_snapshot = {}
		_tx_rollback_only = false
		return res

	var save_res := _persist_current_world()
	if not bool(save_res.get("ok", false)):
		var st := String(save_res.get("status", "rolled_back"))
		if st != "commit_unknown":
			import_world_dict(_tx_root_snapshot)
			_restore_ephemeral_modules(_tx_ephemeral_snapshot)
		_tx_root_snapshot = {}
		_tx_ephemeral_snapshot = {}
		_tx_rollback_only = false
		return {
			"ok": false,
			"status": st,
			"reason": String(save_res.get("reason", "save_failed")),
		}

	dirty_unflushed = false
	_tx_root_snapshot = {}
	_tx_ephemeral_snapshot = {}
	_tx_rollback_only = false
	if event_bus != null:
		event_bus.transaction_committed.emit(op_name, world_revision)
	return res
