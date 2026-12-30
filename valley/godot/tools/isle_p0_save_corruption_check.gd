extends SceneTree
## P0 Save Corruption, Transactional Session & Conservation Regression Suite (Section 4.4).
## Isolated temp save directories only; never touches default user:// saves.
##
## Coverage (Batch 1-3 merged contracts noted per section):
##   1. IsleSave.save_slot_atomic: preserves existing valid .bak on pre-rename failure [S1-P0-02],
##      forensic read-only recovery on corrupt primary, portable bundle export/import SHA-256
##      verification, tamper rejection, and UGC blob traversal rejection [S1-P1-03].
##   2. IsleSession.flush_pending_save: does NOT wipe dirty_unflushed when blocked by read_only
##      or is_ephemeral_scene, while volatile_mode clears cleanly [S1-P0-03].
##   3. IsleFoodEcology.advance_running_freshness: 40/40 full fridge & 40/40 full tent storage
##      never exceed capacity 40 on multi-unit partial spoilage [S1-P0-01].
##   4. IslePockets.can_add / add_item: strict atomicity on mixed-freshness stacks undergoing
##      FIFO fresh_u splitting with zero partial slot mutation [S1-P0-10].
##   5. IsleHome.withdraw_to_pocket: FIFO pop_fifo_fresh_meta() preserves newest units in storage
##      and handles null pockets safely [S1-P0-25].
##   6. IsleMailbox: _mail_seq sync in from_dict() prevents duplicate ID lockup, invalid/negative
##      attachment guard in deliver_letter(), and atomic multi-field attachment claim [S1-P0-08].
##   7. IsleStarlight: payout_if_due() fails closed when overflow_counts is non-empty and
##      mailbox == null, preserving wishes for retry [S1-P0-09].

const IsleSaveScript = preload("res://scripts/isle/core/isle_save.gd")
const IsleSessionScript = preload("res://scripts/isle/core/isle_session.gd")
const IsleContentDBScript = preload("res://scripts/isle/core/isle_content_db.gd")
const IsleFoodEcologyScript = preload("res://scripts/isle/activities/isle_food_ecology.gd")
const IslePocketsScript = preload("res://scripts/isle/player/isle_pockets.gd")
const IsleWalletScript = preload("res://scripts/isle/player/isle_wallet.gd")
const IsleHomeScript = preload("res://scripts/isle/facilities/isle_home.gd")
const IsleMailboxScript = preload("res://scripts/isle/meta/isle_mailbox.gd")
const IsleStarlightScript = preload("res://scripts/isle/meta/isle_starlight.gd")

var _pass: int = 0
var _fail: int = 0
var _failures: Array[String] = []
var _tmp_dirs: Array[String] = []


class _RacingStore extends IsleSaveScript:
	var competing_world: Dictionary
	var competing_blob: Dictionary
	var winner_committed := false

	func _with_slot_lock(slot_name: String, operation: Callable) -> Dictionary:
		if not winner_committed:
			var other := IsleSaveScript.new(root_dir)
			var h := IsleSaveScript.canonical_checksum(competing_blob)
			var blob := other.write_blob_atomic(slot_name, h, competing_blob)
			var save := other.save_slot_atomic(slot_name, competing_world, 1, 0)
			winner_committed = blob.ok and save.ok
			other.set_last_active_slot(slot_name)
		return super._with_slot_lock(slot_name, operation)


class _CounterModule extends RefCounted:
	var counter: int = 0
	var note: String = ""

	func reset_fresh(_seed: int = 0) -> void:
		counter = 0
		note = ""

	func export_state() -> Dictionary:
		return {"counter": counter, "note": note}

	func import_state(d: Dictionary) -> void:
		counter = int(d.get("counter", 0))
		note = String(d.get("note", ""))

	func validate_state() -> Array[String]:
		var errs: Array[String] = []
		if counter < 0:
			errs.append("negative_counter")
		return errs


func _assert(cond: bool, label: String, detail: Variant = "") -> void:
	if cond:
		_pass += 1
		print("  [OK] %s" % label)
	else:
		_fail += 1
		var msg := "%s (%s)" % [label, str(detail)] if not str(detail).is_empty() else label
		_failures.append(msg)
		printerr("  [FAIL] %s" % msg)


func _make_tmp_dir(tag: String) -> String:
	var stamp := "%d_%d_%d" % [int(Time.get_unix_time_from_system()), OS.get_process_id(), int(Time.get_ticks_usec() % 100000)]
	var p := "/tmp/mv_p0_save_%s_%s" % [tag, stamp]
	DirAccess.make_dir_recursive_absolute(p)
	_tmp_dirs.append(p)
	return p


static func _rm_tree(abs_dir: String) -> void:
	if abs_dir.is_empty() or not DirAccess.dir_exists_absolute(abs_dir):
		return
	var d := DirAccess.open(abs_dir)
	if d != null:
		d.list_dir_begin()
		var fn := d.get_next()
		while not fn.is_empty():
			if fn != "." and fn != "..":
				var child := "%s/%s" % [abs_dir.trim_suffix("/"), fn]
				if d.current_is_dir():
					_rm_tree(child)
				else:
					DirAccess.remove_absolute(child)
			fn = d.get_next()
		d.list_dir_end()
	DirAccess.remove_absolute(abs_dir)


func _cleanup_tmp() -> void:
	for p in _tmp_dirs:
		_rm_tree(p)
	_tmp_dirs.clear()


func _initialize() -> void:
	call_deferred("_run_all")


func _run_all() -> void:
	print("=== MaiValley P0 Save Corruption & Conservation Check ===")
	var db := IsleContentDBScript.new()
	var db_ok: bool = db.load_all()
	_assert(db_ok and db.items.size() > 100, "0.1 IsleContentDB loads cleanly", db.items.size())

	_test_save_atomic_bak_and_bundles()
	_test_session_flush_dirty_preservation()
	_test_receipt_rollback_and_repair()
	_test_scoped_rollback()
	_test_food_ecology_full_capacity_guard(db)
	_test_pockets_mixed_freshness_atomicity(db)
	_test_home_withdraw_fifo_freshness(db)
	_test_mailbox_seq_sync_and_attachments(db)
	_test_starlight_fail_closed_without_mailbox()

	_cleanup_tmp()

	if _fail > 0:
		printerr("ISLE_P0_SAVE_CORRUPTION_CHECK_FAIL pass=%d fail=%d" % [_pass, _fail])
		for f_msg in _failures:
			printerr("  -> %s" % f_msg)
		quit(1)
		return
	print("ISLE_P0_SAVE_CORRUPTION_CHECK_PASS pass=%d fail=0" % _pass)
	quit(0)


func _make_minimal_world(slot_id: String, rev: int, ugc_hash: String = "") -> Dictionary:
	var ugc_defs: Dictionary = {}
	if not ugc_hash.is_empty():
		ugc_defs["ugc_test_bench_01"] = {
			"bp_hash": ugc_hash,
			"creator": "clover",
			"name": "测试木凳",
		}
	return {
		"world_schema": IsleSaveScript.SCHEMA,
		"world_id": "isle_%s_20260501" % slot_id,
		"world_seed": 20260501,
		"world_revision": rev,
		"next_seq": rev + 1,
		"receipts": {},
		"receipt_order": [],
		"modules": {
			"onboarding": {"player_name": "小满", "island_name": "海风岛"},
			"wallet": {"pocket_bells": 1000 * rev, "abd_bells": 0},
			"clock": {"last_day_key": 20500 + rev, "high_water_day_key": 20500 + rev},
			"ugc_registry": {"defs": ugc_defs},
		},
	}


func _test_save_atomic_bak_and_bundles() -> void:
	print("-- 1. IsleSave atomic .bak preservation & bundle SHA-256 verification --")
	var root_a := _make_tmp_dir("store_a")
	var root_b := _make_tmp_dir("store_b")
	var store_a := IsleSaveScript.new(root_a, root_a + "/_rec")
	var store_b := IsleSaveScript.new(root_b, root_b + "/_rec")

	var w1 := _make_minimal_world("slot_a", 1)
	var s1: Dictionary = store_a.save_slot_atomic("slot_a", w1, 1, 0)
	_assert(bool(s1.get("ok", false)), "1.1 Initial atomic save gen=1 succeeds", s1)

	var w2 := _make_minimal_world("slot_a", 2)
	var s2: Dictionary = store_a.save_slot_atomic("slot_a", w2, 2, 1)
	_assert(bool(s2.get("ok", false)), "1.2 Second atomic save gen=2 creates valid .bak", s2)

	var bak_path := store_a.backup_path("slot_a")
	var pri_path := store_a.primary_path("slot_a")
	var bak_bytes_before: PackedByteArray = FileAccess.get_file_as_bytes(bak_path)
	var bak_chk_before: Dictionary = store_a.parse_and_validate_file(bak_path)
	_assert(not bak_bytes_before.is_empty() and bool(bak_chk_before.get("ok", false)) and int(bak_chk_before.get("generation", -1)) == 1, "1.3 .bak holds valid generation 1 before gen=3 attempt", bak_chk_before)

	# Post-Batch-1 [S1-P0-02]: .tmp must be written & verified BEFORE touching .bak,
	# so a pre-rename failure leaves BOTH primary (gen 2) and existing .bak (gen 1) untouched!
	var w3 := _make_minimal_world("slot_a", 3)
	store_a._test_fail_before_rename = true
	var s3: Dictionary = store_a.save_slot_atomic("slot_a", w3, 3, 2)
	store_a._test_fail_before_rename = false
	_assert(not bool(s3.get("ok", true)), "1.4 Pre-rename failure aborts gen=3 save", s3)

	var pri_chk_after: Dictionary = store_a.parse_and_validate_file(pri_path)
	var bak_bytes_after: PackedByteArray = FileAccess.get_file_as_bytes(bak_path)
	var bak_chk_after: Dictionary = store_a.parse_and_validate_file(bak_path)
	_assert(bool(pri_chk_after.get("ok", false)) and int(pri_chk_after.get("generation", -1)) == 2, "1.5 Primary remains intact at generation 2 after aborted gen=3", pri_chk_after)
	_assert(bool(bak_chk_after.get("ok", false)) and bak_bytes_after == bak_bytes_before and int(bak_chk_after.get("generation", -1)) == 1, "1.6 Existing valid .bak is NOT truncated or clobbered before .tmp verification [S1-P0-02]", bak_chk_after)

	# Corrupt primary -> read-only recovery from valid .bak without overwriting primary
	var pf := FileAccess.open(pri_path, FileAccess.WRITE)
	_assert(pf != null, "1.7 Corrupt primary fixture writable")
	if pf != null:
		pf.store_string("{corrupt_json_truncated")
		pf.close()
	var open_rec: Dictionary = store_a.open_slot("slot_a")
	_assert(bool(open_rec.get("ok", false)) and bool(open_rec.get("read_only", false)) and bool(open_rec.get("recovered_from_backup", false)), "1.8 Corrupt primary recovers read-only from preserved .bak", open_rec)

	# Bundle export & cross-store import with UGC SHA-256 verification
	var bp_dict := {
		"id": "ugc_test_bench_01",
		"name": "测试木凳",
		"archetype": "ugc_primitive_assembly",
		"primitives": [{"kind": "box", "size": [0.8, 0.4, 0.4], "ramp": "wood_oak"}],
	}
	var bp_hash := IsleSaveScript.canonical_checksum(bp_dict)
	var wb_r: Dictionary = store_a.write_blob_atomic("slot_b", bp_hash, bp_dict)
	_assert(bool(wb_r.get("ok", false)), "1.9 UGC sidecar blob writes atomically", wb_r)
	var w_b := _make_minimal_world("slot_b", 1, bp_hash)
	var sb_r: Dictionary = store_a.save_slot_atomic("slot_b", w_b, 1, 0)
	_assert(bool(sb_r.get("ok", false)), "1.10 Slot B with UGC reference saves cleanly", sb_r)

	var bundle_p := root_a + "/portable_test.mvsave.json"
	var exp1: Dictionary = store_a.export_slot_bundle("slot_b", bundle_p)
	_assert(bool(exp1.get("ok", false)) and int(exp1.get("ugc_count", 0)) == 1 and not String(exp1.get("bundle_checksum", "")).is_empty(), "1.11 Bundle export succeeds with SHA-256 & 1 UGC blob", exp1)
	var exp2: Dictionary = store_a.export_slot_bundle("slot_b", bundle_p)
	_assert(bool(exp2.get("ok", false)), "1.12 Re-exporting bundle over existing path succeeds atomically [S1-P0-02]", exp2)

	var imp_ok: Dictionary = store_b.import_slot_bundle(bundle_p, "slot_imp")
	_assert(bool(imp_ok.get("ok", false)) and int(imp_ok.get("ugc_count", 0)) == 1, "1.13 Cross-store bundle import succeeds", imp_ok)
	var blob_ver: Dictionary = store_b.read_blob_verified("slot_imp", bp_hash)
	_assert(bool(blob_ver.get("ok", false)), "1.14 Imported UGC sidecar passes SHA-256 verification", blob_ver)
	_test_new_slot_ownership(bundle_p, bp_hash)

	# Path traversal rejection on UGC sidecar read [S1-P1-03]
	var trav_r: Dictionary = store_b.read_blob_verified("slot_imp", "../isle")
	_assert(not bool(trav_r.get("ok", true)), "1.15 Non-SHA256 traversal path rejected by read_blob_verified [S1-P1-03]", trav_r)

	# Tamper outer bundle payload -> must reject with bundle_checksum_mismatch
	var raw_bundle: Variant = JSON.parse_string(FileAccess.get_file_as_string(bundle_p))
	_assert(raw_bundle is Dictionary, "1.16 Exported bundle parses as Dictionary")
	var tam_outer: Dictionary = (raw_bundle as Dictionary).duplicate(true)
	var tam_p1: Dictionary = tam_outer["payload"] as Dictionary
	tam_p1["source_slot"] = "tampered_slot"
	var tam_outer_path := root_a + "/tampered_outer.mvsave.json"
	var tf1 := FileAccess.open(tam_outer_path, FileAccess.WRITE)
	tf1.store_string(JSON.stringify(tam_outer))
	tf1.close()
	var chk_outer: Dictionary = store_b.inspect_bundle_file(tam_outer_path)
	_assert(not bool(chk_outer.get("ok", true)) and String(chk_outer.get("reason", "")) == "bundle_checksum_mismatch", "1.17 Tampered outer bundle rejected by checksum", chk_outer)

	# Tamper inner UGC blob + recompute outer checksum -> must reject with ugc_blob_hash_mismatch
	var tam_inner: Dictionary = (raw_bundle as Dictionary).duplicate(true)
	var tam_p2: Dictionary = tam_inner["payload"] as Dictionary
	var blobs2: Dictionary = tam_p2["ugc_blobs"] as Dictionary
	var mutated_bp: Dictionary = (blobs2[bp_hash] as Dictionary).duplicate(true)
	mutated_bp["name"] = "被篡改的木凳"
	blobs2[bp_hash] = mutated_bp
	tam_inner["bundle_checksum"] = IsleSaveScript.canonical_checksum(tam_p2)
	var tam_inner_path := root_a + "/tampered_ugc.mvsave.json"
	var tf2 := FileAccess.open(tam_inner_path, FileAccess.WRITE)
	tf2.store_string(JSON.stringify(tam_inner))
	tf2.close()
	var chk_inner: Dictionary = store_b.inspect_bundle_file(tam_inner_path)
	_assert(not bool(chk_inner.get("ok", true)) and String(chk_inner.get("reason", "")) == "ugc_blob_hash_mismatch", "1.18 Tampered inner UGC blob rejected by SHA-256 check", chk_inner)


func _test_new_slot_ownership(bundle: String, imported_hash: String) -> void:
	for recovery in [false, true]:
		var label := "recovery" if recovery else "import"
		var base := _make_tmp_dir(label)
		var store := _RacingStore.new(base, base + "/archive")
		var source := IsleSaveScript.new(base)
		if recovery:
			_assert(source.import_slot_bundle(bundle, "slot_1").ok, "Recovery source imported")
			var src := source.open_slot("slot_1")
			_assert(source.save_slot_atomic("slot_1", src.world, 2, 1).ok, "Recovery backup created")
		store.competing_blob = {"name": "winner"}
		var h := IsleSaveScript.canonical_checksum(store.competing_blob)
		store.competing_world = _make_minimal_world("winner", 9, h)
		var lost := store.recover_slot_from_backup("slot_1", "slot_2") if recovery else store.import_slot_bundle(bundle, "slot_2")
		_assert(store.winner_committed and not lost.ok, label + " detects concurrent claim", lost)
		var winner := source.open_slot("slot_2")
		_assert(winner.ok and winner.world.get("world_id") == store.competing_world.world_id, label + " preserves committed winner")
		_assert(source.get_last_active_slot() == "slot_2" and source.read_blob_verified("slot_2", h).ok, label + " preserves index and UGC")
		_assert(not FileAccess.file_exists(source.ugc_blob_path("slot_2", imported_hash)), label + " never writes into competing slot")
		store._test_fail_before_rename = true
		var failed := store.recover_slot_from_backup("slot_1", "slot_3") if recovery else store.import_slot_bundle(bundle, "slot_3")
		_assert(not failed.ok and not DirAccess.dir_exists_absolute(store.slot_dir("slot_3")), label + " removes own unpublished files")
		store._test_fail_before_rename = false
		store._test_fail_after_rename_readback = true
		var pending := store.recover_slot_from_backup("slot_1", "slot_3") if recovery else store.import_slot_bundle(bundle, "slot_3")
		_assert(pending.get("status") == "commit_unknown" and source.slot_exists("slot_3") and source.open_slot("slot_3").ok, label + " retains uncertain primary", pending)
		_assert(source.read_blob_verified("slot_3", imported_hash).ok and source.get_last_active_slot() == "slot_2", label + " retains uncertain UGC without changing index")


func _test_session_flush_dirty_preservation() -> void:
	print("-- 2. IsleSession.flush_pending_save dirty_unflushed preservation [S1-P0-03] --")
	var root_s := _make_tmp_dir("session")
	var store := IsleSaveScript.new(root_s, root_s + "/_rec")
	var sess := IsleSessionScript.new(store, null)
	var mod := _CounterModule.new()
	sess.register_module("counter", mod)

	var open_r: Dictionary = sess.open_or_create("sess_slot", 20260501)
	_assert(bool(open_r.get("ok", false)) and bool(open_r.get("is_new", false)), "2.1 Fresh session opens cleanly", open_r)

	var c1: Dictionary = sess.commit_op("player", "init", func() -> Dictionary:
		mod.counter = 1
		mod.note = "gen1"
		return {"ok": true}
	)
	_assert(bool(c1.get("ok", false)) and sess.save_generation == 1 and not sess.dirty_unflushed, "2.2 Initial commit persists gen=1", c1)

	var c2: Dictionary = sess.commit_op("player", "deferred_step", func() -> Dictionary:
		mod.counter = 2
		mod.note = "dirty_val"
		return {"ok": true}
	, "", {}, true)
	_assert(bool(c2.get("ok", false)) and String(c2.get("status", "")) == "committed_deferred" and sess.dirty_unflushed, "2.3 Deferred commit sets dirty_unflushed=true", c2)

	# Post-Batch-1 [S1-P0-03]: read_only MUST NOT wipe dirty_unflushed
	sess.read_only = true
	var f_ro: Dictionary = sess.flush_pending_save(true, "test_ro")
	_assert(not bool(f_ro.get("ok", true)) and not bool(f_ro.get("flushed", true)), "2.4 flush_pending_save reports blocked failure under read_only [S1-P0-03]", f_ro)
	_assert(sess.dirty_unflushed, "2.5 dirty_unflushed preserved when blocked by read_only [S1-P0-03]")
	sess.read_only = false

	# Post-Batch-1 [S1-P0-03]: is_ephemeral_scene MUST NOT wipe dirty_unflushed
	sess.is_ephemeral_scene = true
	var f_eph: Dictionary = sess.flush_pending_save(true, "test_eph")
	_assert(not bool(f_eph.get("ok", true)) and not bool(f_eph.get("flushed", true)), "2.6 flush_pending_save reports blocked failure under is_ephemeral_scene [S1-P0-03]", f_eph)
	_assert(sess.dirty_unflushed, "2.7 dirty_unflushed preserved when blocked by is_ephemeral_scene [S1-P0-03]")
	sess.is_ephemeral_scene = false

	# Normal flush persists deferred mutations cleanly
	var f_ok: Dictionary = sess.flush_pending_save(false, "test_real_flush")
	_assert(bool(f_ok.get("ok", false)) and bool(f_ok.get("flushed", false)) and not sess.dirty_unflushed and sess.save_generation == 2, "2.8 Unblocked flush persists deferred state to gen=2", f_ok)

	# volatile_mode clears dirty_unflushed cleanly
	sess.volatile_mode = true
	sess.dirty_unflushed = true
	var f_vol: Dictionary = sess.flush_pending_save(false, "test_volatile")
	_assert(bool(f_vol.get("ok", false)) and not bool(f_vol.get("flushed", true)) and not sess.dirty_unflushed, "2.9 volatile_mode clears dirty_unflushed cleanly [S1-P0-03]", f_vol)


func _test_receipt_rollback_and_repair() -> void:
	var store := IsleSaveScript.new(_make_tmp_dir("receipts"))
	var sess := IsleSessionScript.new(store)
	var ok := func() -> Dictionary: return {"ok": true}
	_assert(sess.open_or_create("slot_1").ok and sess.commit_op("p", "op", ok, "a").ok, "Receipt baseline persisted")
	var initial := sess.export_world_dict()
	var nested := func() -> Dictionary:
		var first := sess.commit_op("p", "op", ok, "nested")
		var again := sess.commit_op("p", "op", ok, "nested")
		return {"ok": first.ok and again.get("replayed", false)}
	store._test_fail_before_rename = true
	for i in 2:
		var failed := sess.commit_op("p", "outer", nested, "fail")
		_assert(failed.get("reason") == "tmp_verify_failed" and sess.export_world_dict() == initial, "Failed nested save %d restores all receipts and their order" % i, failed)
	store._test_fail_before_rename = false
	_assert(sess.commit_op("p", "op", ok, "a").get("replayed", false) and sess.commit_op("p", "op", ok, "a", {"n": 2}).get("reason") == "request_id_conflict", "Rollback preserves replay and rejects changed arguments")
	_assert(sess.commit_op("p", "outer", nested, "outer").ok and sess._receipt_order == ["a", "nested", "outer"], "Nested requests commit once in completion order")
	var drift := sess.export_world_dict()
	drift.receipt_order = ["outer", "outer", "stale"]
	drift.receipts["old"] = drift.receipts.a.duplicate(true)
	drift.receipts.old.erase("revision")
	drift.receipts.old.result.erase("revision")
	_assert(store.save_slot_atomic("slot_2", drift, 1, 0).ok, "Malformed legacy order fixture written")
	var other := IsleSessionScript.new(store)
	_assert(other.open_or_create("slot_2").ok and other._receipt_order == ["a", "outer", "nested", "old"] and other.lookup_receipt("p", "op", "old").found, "Repair deduplicates the index and retains receipts of uncertain age", other._receipt_order)
	for i in IsleSessionScript.MAX_RECEIPTS:
		var added := sess.commit_op("p", "op", ok, "new%d" % i)
		if not added.ok:
			_assert(false, "Append receipt %d" % i, added)
			return
	var reopened := IsleSessionScript.new(store)
	_assert(reopened.open_or_create("slot_1").ok and reopened._receipts.size() == 256 and reopened._receipt_order.size() == 256 and reopened._receipt_order.front() == "new0" and not reopened.lookup_receipt("p", "op", "a").found, "Reopen preserves the 256 newest receipts after rollback")
	var overflow := reopened.export_world_dict()
	overflow.receipts["a"] = initial.receipts.a
	_assert(store.save_slot_atomic("slot_3", overflow, 1, 0).ok and other.open_or_create("slot_3").ok and other._receipt_order == reopened._receipt_order and other._receipts == reopened._receipts, "Orphaned old receipt above capacity evicted by revision")
	overflow.receipts["a"] = overflow.receipts.new0.duplicate(true)
	_assert(store.save_slot_atomic("slot_3", overflow, 2, 1).ok and other.open_or_create("slot_3").get("reason") == "ambiguous_receipt_eviction" and other.read_only, "Ambiguous eviction across a nested commit blocks writes")


func _test_scoped_rollback() -> void:
	var store := IsleSaveScript.new(_make_tmp_dir("scope"))
	var sess := IsleSessionScript.new(store)
	var room := _CounterModule.new()
	var ledger := _CounterModule.new()
	var runtime := _CounterModule.new()
	sess.register_module("home", room)
	sess.register_module("wallet", ledger)
	sess.register_ephemeral_module("runtime", runtime.export_state, runtime.import_state)
	_assert(sess.open_or_create("slot_1").ok and sess.commit_op("p", "init", func(): return {"ok": true}).ok, "Scoped session initialized")
	var scope := PackedStringArray(["home"])
	var baseline := sess.export_world_dict()
	var outer := func() -> Dictionary:
		_assert(sess._tx_root_snapshot.modules.keys() == ["home"] and sess._tx_ephemeral_snapshot.is_empty(), "Room snapshot excludes unrelated persistent and runtime modules")
		room.counter += 1
		sess.alloc_id()
		return sess.commit_op("p", "inner", func() -> Dictionary:
			ledger.counter += 1
			runtime.counter += 1
			return {"ok": true}
		, "", {}, true, PackedStringArray(["wallet", "runtime"]))
	store._test_fail_before_rename = true
	var failed := sess.commit_op("p", "outer", outer, "outer", {}, true, scope)
	store._test_fail_before_rename = false
	_assert(failed.get("reason") == "tmp_verify_failed" and sess.export_world_dict() == baseline and runtime.counter == 0, "Nested scope expands before writes and restores the complete world on disk failure")
	var rolled := sess.commit_op("p", "outer", func() -> Dictionary:
		room.counter = 1
		return sess.commit_op("p", "all", func() -> Dictionary:
			runtime.counter = 4
			room.counter = 2
			ledger.counter = 3
			return {"ok": false, "reason": "inner_failure"}
		)
	, "", {}, true, scope)
	_assert(not rolled.ok and sess.export_world_dict() == baseline and runtime.counter == 0, "Nested full snapshot retains original outer values")
	var invalid := sess.commit_op("p", "invalid", func() -> Dictionary:
		room.counter += 1
		return {"ok": true}
	, "", {}, true, PackedStringArray(["unknown"]))
	_assert(invalid.get("reason") == "unknown_transaction_module" and sess.export_world_dict() == baseline, "Unknown scope rejects before mutation")
	ledger.counter = -1
	var checked := sess.commit_op("p", "validate", func() -> Dictionary:
		room.counter += 1
		return {"ok": true}
	, "", {}, true, scope)
	_assert(checked.get("reason") == "validation_failed" and room.counter == 0, "Validation includes modules outside the write set")


func _test_food_ecology_full_capacity_guard(db: IsleContentDBScript) -> void:
	print("-- 3. IsleFoodEcology 40/40 container capacity guard [S1-P0-01] --")
	var home := IsleHomeScript.new()
	home.reset_fresh(0)
	var eco := IsleFoodEcologyScript.new()

	# Fill fridge_items to exact FRIDGE_CAPACITY (40/40) with zero spoiled_food slots:
	# 38 shelf-stable slots + 2 partial-decay fruit_apple stacks (11 expiring units + 2 surviving units).
	for _i in range(38):
		home.fridge_items.append({"id": "dish_apple_jam", "qty": 1, "durability": 0, "variant": "", "meta": {}})
	home.fridge_items.append({
		"id": "fruit_apple",
		"qty": 7,
		"durability": 0,
		"variant": "",
		"meta": {"fresh_u": [10, 10, 10, 10, 10, 10, 250000], "fresh_state": IsleFoodEcologyScript.STATE_STALE},
	})
	home.fridge_items.append({
		"id": "fruit_apple",
		"qty": 6,
		"durability": 0,
		"variant": "",
		"meta": {"fresh_u": [10, 10, 10, 10, 10, 250000], "fresh_state": IsleFoodEcologyScript.STATE_STALE},
	})
	_assert(home.fridge_items.size() == IsleHomeScript.FRIDGE_CAPACITY and home.validate_state().is_empty(), "3.1 Full 40/40 fridge fixture starts valid", home.validate_state())

	# Fill tent storage_items (stage=0 -> TENT_CHEST_STORAGE_CAPACITY == 40) to exact 40/40 as well
	for _j in range(38):
		home.storage_items.append({"id": "dish_apple_jam", "qty": 1, "durability": 0, "variant": "", "meta": {}})
	home.storage_items.append({
		"id": "fruit_apple",
		"qty": 7,
		"durability": 0,
		"variant": "",
		"meta": {"fresh_u": [10, 10, 10, 10, 10, 10, 250000], "fresh_state": IsleFoodEcologyScript.STATE_STALE},
	})
	home.storage_items.append({
		"id": "fruit_apple",
		"qty": 6,
		"durability": 0,
		"variant": "",
		"meta": {"fresh_u": [10, 10, 10, 10, 10, 250000], "fresh_state": IsleFoodEcologyScript.STATE_STALE},
	})
	_assert(home.storage_items.size() == IsleHomeScript.TENT_CHEST_STORAGE_CAPACITY and home.validate_state().is_empty(), "3.2 Full 40/40 storage fixture starts valid", home.validate_state())

	# Advance 600s unchilled: 11 units spoil in fridge and 11 in storage while original 2 stacks retain 1 unit each
	var dec: Dictionary = eco.advance_running_freshness(600.0, null, home, db, false)
	_assert(bool(dec.get("changed", false)) and int(dec.get("spoiled_count", 0)) == 22, "3.3 advance_running_freshness decays 22 expired units", dec)
	_assert(home.fridge_items.size() <= IsleHomeScript.FRIDGE_CAPACITY, "3.4 Full 40/40 fridge never exceeds capacity 40 after partial decay [S1-P0-01]", home.fridge_items.size())
	_assert(home.storage_items.size() <= home.get_storage_capacity(), "3.5 Full 40/40 storage never exceeds capacity 40 after partial decay [S1-P0-01]", home.storage_items.size())
	_assert(home.validate_state().is_empty(), "3.6 IsleHome.validate_state() stays valid (no session brick) [S1-P0-01]", home.validate_state())


func _test_pockets_mixed_freshness_atomicity(db: IsleContentDBScript) -> void:
	print("-- 4. IslePockets can_add / add_item mixed-freshness atomicity [S1-P0-10] --")
	var pockets := IslePocketsScript.new()
	pockets.setup(db, 20)

	# Slots 0 & 1 each hold 8 aging apples (stack limit = 10 -> 2 room each).
	# Slots 2..19 are completely filled with stones -> 0 free slots.
	var aging_u: Array[int] = [100000, 100000, 100000, 100000, 100000, 100000, 100000, 100000]
	pockets.slots[0] = {
		"id": "fruit_apple",
		"qty": 8,
		"durability": 0,
		"variant": "",
		"meta": {"fresh_u": aging_u.duplicate(), "fresh_state": IsleFoodEcologyScript.STATE_AGING},
	}
	pockets.slots[1] = {
		"id": "fruit_apple",
		"qty": 8,
		"durability": 0,
		"variant": "",
		"meta": {"fresh_u": aging_u.duplicate(), "fresh_state": IsleFoodEcologyScript.STATE_AGING},
	}
	for i in range(2, 20):
		pockets.slots[i] = {"id": "stone", "qty": 30, "durability": 0, "variant": "", "meta": {}}
	_assert(pockets.count_free_slots() == 0, "4.1 Pocket fixture has 0 free slots")

	# Incoming 4 apples: 2 aging (100000) + 2 fresh (250000). Overall state = "aging".
	# After slot 0 takes 2 aging units, remaining 2 transition to "fresh" -> incompatible with slot 1 ("aging")!
	var mixed_meta := {
		"fresh_u": [100000, 100000, 250000, 250000],
		"fresh_state": IsleFoodEcologyScript.STATE_AGING,
	}
	var snap_before: Dictionary = pockets.to_dict()
	var can_full: bool = pockets.can_add("fruit_apple", 4, "", mixed_meta)
	_assert(not can_full, "4.2 can_add() detects FIFO state transition incompatibility when pockets full [S1-P0-10]")
	var add_fail: Dictionary = pockets.add_item("fruit_apple", 4, -1, "", mixed_meta)
	_assert(not bool(add_fail.get("ok", true)) and int(add_fail.get("added", -1)) == 0, "4.3 add_item() refuses partial write on full mixed-freshness split [S1-P0-10]", add_fail)
	_assert(pockets.to_dict() == snap_before, "4.4 Rejected add_item() leaves slot 0 completely untouched (atomic) [S1-P0-10]")

	# Free 1 slot (slot 19) -> now 2 aging merge into slot 0 and 2 fresh land in slot 19 cleanly
	pockets.slots[19] = {}
	_assert(pockets.can_add("fruit_apple", 4, "", mixed_meta), "4.5 can_add() succeeds once 1 empty slot exists for promoted fresh remainder")
	var add_ok: Dictionary = pockets.add_item("fruit_apple", 4, -1, "", mixed_meta)
	var s0 := pockets.get_slot(0)
	var s19 := pockets.get_slot(19)
	_assert(bool(add_ok.get("ok", false)) and int(add_ok.get("added", 0)) == 4 and int(add_ok.get("overflow", -1)) == 0, "4.6 add_item() places all 4 mixed-freshness apples atomically", add_ok)
	_assert(int(s0.get("qty", 0)) == 10 and int(s19.get("qty", 0)) == 2 and String((s19.get("meta", {}) as Dictionary).get("fresh_state", "")) == IsleFoodEcologyScript.STATE_FRESH, "4.7 Slot 0 takes 2 aging FIFO and slot 19 receives 2 fresh units", [s0, s19])


func _test_home_withdraw_fifo_freshness(db: IsleContentDBScript) -> void:
	print("-- 5. IsleHome.withdraw_to_pocket FIFO freshness split [S1-P0-25] --")
	var home := IsleHomeScript.new()
	home.reset_fresh(0)
	home.stage = 1
	var pockets := IslePocketsScript.new()
	pockets.setup(db, 20)

	# 10 apples in storage: 3 oldest (100000s, aging) + 7 newest (250000s, fresh)
	var orig_u: Array[int] = [100000, 100000, 100000, 250000, 250000, 250000, 250000, 250000, 250000, 250000]
	home.storage_items.append({
		"id": "fruit_apple",
		"qty": 10,
		"durability": 0,
		"variant": "",
		"meta": {"fresh_u": orig_u, "fresh_state": IsleFoodEcologyScript.STATE_AGING},
	})

	# Null pockets guard must fail cleanly without crashing
	var null_r: Dictionary = home.withdraw_to_pocket(0, 1, null, db)
	_assert(not bool(null_r.get("ok", true)), "5.1 withdraw_to_pocket rejects null pockets safely [S1-P0-25]", null_r)

	# Withdraw 3 apples -> pockets gets [100000, 100000, 100000] (aging), storage retains 7 x 250000 (fresh)
	var wr: Dictionary = home.withdraw_to_pocket(0, 3, pockets, db)
	_assert(bool(wr.get("ok", false)) and int(wr.get("qty", 0)) == 3, "5.2 withdraw_to_pocket withdraws 3 of 10 apples", wr)
	var p_slot := pockets.get_slot(0)
	var p_meta: Dictionary = p_slot.get("meta", {}) as Dictionary
	var p_u: Array = p_meta.get("fresh_u", []) as Array
	var rem_st: Dictionary = home.storage_items[0]
	var rem_meta: Dictionary = rem_st.get("meta", {}) as Dictionary
	var rem_u: Array = rem_meta.get("fresh_u", []) as Array
	_assert(int(p_slot.get("qty", 0)) == 3 and p_u.size() == 3 and int(p_u[0]) == 100000 and int(p_u[2]) == 100000, "5.3 Withdrawn stack receives 3 oldest FIFO fresh_u entries [S1-P0-25]", p_u)
	_assert(int(rem_st.get("qty", 0)) == 7 and rem_u.size() == 7 and int(rem_u[0]) == 250000 and String(rem_meta.get("fresh_state", "")) == IsleFoodEcologyScript.STATE_FRESH, "5.4 Storage preserves 7 newest fresh_u entries & promotes state to fresh [S1-P0-25]", rem_meta)


func _test_mailbox_seq_sync_and_attachments(db: IsleContentDBScript) -> void:
	print("-- 6. IsleMailbox _mail_seq sync & attachment validation [S1-P0-08] --")
	var mb_lag := IsleMailboxScript.new()
	mb_lag.from_dict({
		"_v": 1,
		"mail_seq": 0,
		"letters": [
			{
				"id": "mail_00005",
				"sender": "海风邮差",
				"title": "旧信",
				"body": "正文",
				"day_key": 1,
				"read": true,
				"attachment": {},
				"claimed": true,
			}
		],
	})
	var next_l: Dictionary = mb_lag.deliver_letter("海风邮差", "新信", "正文", 2, {"item_id": "fruit_apple", "qty": 1})
	var next_id := String(next_l.get("id", ""))
	var ids_unique := true
	var seen_ids: Dictionary = {}
	for lv in mb_lag.letters:
		var lid := String(lv.get("id", ""))
		if lid.is_empty() or seen_ids.has(lid):
			ids_unique = false
		seen_ids[lid] = true
	_assert(next_id != "mail_00005" and next_id != "mail_00001" and ids_unique, "6.1 from_dict() syncs _mail_seq past existing mail_00005 so next letter never collides [S1-P0-08]", next_id)

	# Invalid attachment sanitization / rejection on clean mailbox
	var mb := IsleMailboxScript.new()
	mb.deliver_letter("系统", "零数量测试", "正文", 3, {"item_id": "fruit_apple", "qty": 0})
	mb.deliver_letter("系统", "负数量测试", "正文", 3, {"item_id": "fruit_apple", "qty": -2})
	mb.deliver_letter("系统", "负金币测试", "正文", 3, {"bells": -500})
	_assert(mb.validate_state().is_empty(), "6.2 deliver_letter() blocks/strips zero-qty & negative attachments without corrupting validate_state [S1-P0-08]", mb.validate_state())

	# Valid multi-field attachment (item + bells) atomic claim + full-pocket rollback protection
	var mb_combo := IsleMailboxScript.new()
	var combo: Dictionary = mb_combo.deliver_letter("麦叔", "礼包", "附带苹果与贝里", 4, {"item_id": "fruit_apple", "qty": 2, "bells": 500})
	var combo_id := String(combo.get("id", ""))
	_assert(not combo_id.is_empty() and mb_combo.validate_state().is_empty(), "6.3 Valid item+bells attachment delivers cleanly", combo)

	var pockets := IslePocketsScript.new()
	pockets.setup(db, 20)
	var wallet := IsleWalletScript.new()
	# Fill all 20 slots so item cannot fit -> bells MUST NOT be credited either!
	for i in range(20):
		pockets.slots[i] = {"id": "stone", "qty": 30, "durability": 0, "variant": "", "meta": {}}
	var cl_fail: Dictionary = mb_combo.claim_attachment(combo_id, pockets, wallet)
	_assert(not bool(cl_fail.get("ok", true)) and wallet.pocket_bells == 0 and mb_combo.unclaimed_count() >= 1, "6.4 Full-pocket claim rejects atomically without crediting bells", [cl_fail, wallet.pocket_bells])

	# Free 1 slot -> claim succeeds and credits BOTH 2 apples and 500 bells
	pockets.slots[0] = {}
	var cl_ok: Dictionary = mb_combo.claim_attachment(combo_id, pockets, wallet)
	_assert(bool(cl_ok.get("ok", false)) and pockets.count_item("fruit_apple") == 2 and wallet.pocket_bells == 500, "6.5 Multi-field attachment credits both item and bells atomically", cl_ok)


func _test_starlight_fail_closed_without_mailbox() -> void:
	print("-- 7. IsleStarlight fail-closed on overflow when mailbox == null [S1-P0-09] --")
	var star := IsleStarlightScript.new()
	star.reset_fresh()
	star.night_dk = 200
	star.wished = [0, 1, 2]
	star.paid_night_dk = -1

	# tile_map == null forces all 3 shards into overflow_counts; mailbox == null MUST fail closed!
	var pay_fail: Dictionary = star.payout_if_due(201, null, null, 20260501, 201)
	_assert(not bool(pay_fail.get("ok", true)), "7.1 payout_if_due fails closed when overflow_counts non-empty and mailbox == null [S1-P0-09]", pay_fail)
	_assert(star.wished.size() == 3 and star.paid_night_dk != 200, "7.2 Failed overflow settlement preserves all 3 wishes for retry [S1-P0-09]", star.to_dict())

	# Providing a valid mailbox settles all 3 shards cleanly with exact conservation
	var mb := IsleMailboxScript.new()
	var pay_ok: Dictionary = star.payout_if_due(201, null, mb, 20260501, 201)
	var mailed_total := 0
	for lv in mb.letters:
		var att: Dictionary = lv.get("attachment", {}) as Dictionary
		if not String(att.get("item_id", "")).is_empty():
			mailed_total += int(att.get("qty", 0))
	_assert(bool(pay_ok.get("ok", false)) and bool(pay_ok.get("settled", false)) and int(pay_ok.get("mailed", 0)) == 3 and mailed_total == 3, "7.3 Retry with mailbox mails all 3 star shards with exact conservation", [pay_ok, mailed_total])
	_assert(star.wished.is_empty() and star.paid_night_dk == 200, "7.4 Successful settlement marks night_dk=200 paid and clears wished", star.to_dict())
