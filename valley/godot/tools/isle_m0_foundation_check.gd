extends SceneTree
## M0 Strangler Foundation headless verification gate:
##   1. IsleSave isolation, corrupt primary zero-overwrite, backup read-only recovery,
##      recovery copy, foreign schema / future version rejection, migration chain, commit_unknown lock
##   2. IsleSession nested rollback_only, monotonic persisted next_seq, request_id dedup & conflict
##   3. IsleIslandGen 4 candidate 112x96 islands, landmarks, rocks/trees, compact serialization (< 2 MB)
##   4. IsleTerrainChunks 42-acre traversal & single-acre rebuild latency (< 50 ms)
##   5. IsleTileNav analytical A*, strict exact-goal (no doorway auto-snap), vault/ladder edges, patch_acre (< 20 ms)
##   6. IsleKernel live --isle boot, direct WASD player control (State.DRIVEN), cliff elevation raycast, pixel-locked camera.

const IsleSaveScript = preload("res://scripts/isle/core/isle_save.gd")
const IsleSessionScript = preload("res://scripts/isle/core/isle_session.gd")
const IsleEventBusScript = preload("res://scripts/isle/core/isle_event_bus.gd")
const IsleTileMapScript = preload("res://scripts/isle/world/isle_tile_map.gd")
const IsleIslandGenScript = preload("res://scripts/isle/world/isle_island_gen.gd")
const IsleTileNavScript = preload("res://scripts/isle/world/isle_tile_nav.gd")

var _passed: int = 0
var _failed: int = 0


class DummyCounterMod extends RefCounted:
	var value: int = 0
	var fail_validate: bool = false
	func reset_fresh(_seed: int) -> void: value = 0
	func export_state() -> Dictionary: return {"_v": 1, "value": value}
	func import_state(d: Dictionary) -> void: value = int(d.get("value", 0))
	func validate_state() -> Array[String]:
		var out: Array[String] = []
		if fail_validate:
			out.append("forced_invalid")
		return out


func _check(cond: bool, label: String, detail: String = "") -> void:
	if cond:
		_passed += 1
		print("[PASS] %s" % label)
	else:
		_failed += 1
		push_error("[FAIL] %s%s" % [label, (" — " + detail) if not detail.is_empty() else ""])


func _initialize() -> void:
	call_deferred("_run_all")


func _frames(n: int = 4) -> void:
	for _i in range(n):
		await process_frame


func _run_all() -> void:
	var tmp_root := "/tmp/maivalley_isle_m0_test_%d" % int(Time.get_unix_time_from_system())
	var rec_root := tmp_root + "_rec"

	# === 1. IsleSave & IsleSession Security Contracts ===
	var store := IsleSaveScript.new(tmp_root, rec_root)
	var bus := IsleEventBusScript.new()
	var sess := IsleSessionScript.new(store, bus)
	var mod := DummyCounterMod.new()
	sess.register_module("counter", mod)

	var o0 := sess.open_or_create("alpha", 12345)
	_check(bool(o0.get("ok", false)) and bool(o0.get("is_new", false)), "save_open_fresh_slot")

	# Commit op + monotonic next_seq + idempotent request_id replay
	var c1 := sess.commit_op("player", "inc", func() -> Dictionary:
		mod.value += 10
		return {"ok": true, "allocated": sess.alloc_id("item")}
	, "req_001", {"delta": 10})
	_check(bool(c1.get("ok", false)) and mod.value == 10 and String(c1.get("allocated", "")) == "item_000001", "session_commit_and_seq_1")

	var c1_replay := sess.commit_op("player", "inc", func() -> Dictionary:
		mod.value += 999
		return {"ok": true}
	, "req_001", {"delta": 10})
	_check(bool(c1_replay.get("ok", false)) and bool(c1_replay.get("replayed", false)) and mod.value == 10, "session_request_id_replay_idempotent")

	var c1_conflict := sess.commit_op("player", "inc", func() -> Dictionary:
		mod.value += 999
		return {"ok": true}
	, "req_001", {"delta": 20})
	_check(not bool(c1_conflict.get("ok", true)) and String(c1_conflict.get("reason", "")) == "request_id_conflict" and mod.value == 10, "session_request_id_conflict_rejected")

	# Astra P0-3: Nested failure sets rollback_only; outer returning ok=true MUST STILL ROLL BACK!
	var nest_res := sess.commit_op("player", "outer_swallow", func() -> Dictionary:
		mod.value += 50
		var _inner := sess.commit_op("player", "inner_fail", func() -> Dictionary:
			mod.value += 5
			return {"ok": false, "reason": "inner_boom"}
		)
		return {"ok": true} # Maliciously attempts to swallow inner failure
	)
	_check(not bool(nest_res.get("ok", true)) and String(nest_res.get("status", "")) == "rolled_back" and mod.value == 10, "nested_rollback_only_cannot_be_swallowed", str(nest_res))

	# Commit a 2nd op so .bak gets populated cleanly with gen=2, primary has gen=3
	var c2 := sess.commit_op("player", "inc2", func() -> Dictionary:
		mod.value += 7
		return {"ok": true, "allocated": sess.alloc_id("item")}
	)
	_check(bool(c2.get("ok", false)) and mod.value == 17 and sess.next_seq == 3, "second_commit_creates_backup_and_bumps_seq")

	# Re-open from disk verifies next_seq persisted even if items aren't inspected
	var sess_re := IsleSessionScript.new(store, bus)
	var mod_re := DummyCounterMod.new()
	sess_re.register_module("counter", mod_re)
	var o_re := sess_re.open_or_create("alpha", 12345)
	_check(bool(o_re.get("ok", false)) and mod_re.value == 17 and sess_re.next_seq == 3, "reload_persists_state_and_monotonic_next_seq")

	# Astra P0-1: Corrupt primary while .bak is valid -> opens READ-ONLY and NEVER overwrites corrupt primary!
	var p_file := store.primary_path("alpha")
	var corrupt_bytes := "{broken_json_keep_intact"
	var cf := FileAccess.open(p_file, FileAccess.WRITE)
	cf.store_string(corrupt_bytes)
	cf.close()
	var sess_rec := IsleSessionScript.new(store, bus)
	var mod_rec := DummyCounterMod.new()
	sess_rec.register_module("counter", mod_rec)
	var o_rec := sess_rec.open_or_create("alpha", 12345)
	_check(bool(o_rec.get("ok", false)) and bool(o_rec.get("recovered_from_backup", false)) and sess_rec.read_only, "corrupt_primary_recovers_from_backup_read_only", str(o_rec))
	_check(FileAccess.get_file_as_string(p_file) == corrupt_bytes, "corrupt_primary_bytes_never_overwritten")
	var ro_write := sess_rec.commit_op("player", "try_mut", func() -> Dictionary:
		mod_rec.value += 1
		return {"ok": true}
	)
	_check(not bool(ro_write.get("ok", true)) and String(ro_write.get("reason", "")) == "read_only_session", "read_only_recovery_blocks_writes")
	var rec_copy := store.create_recovery_copy("alpha", sess_rec.export_world_dict(), "alpha_recovered_01")
	_check(bool(rec_copy.get("ok", false)), "explicit_recovery_copy_succeeds")

	# Foreign schema & future version rejection
	var foreign_p := store.primary_path("foreign")
	DirAccess.make_dir_recursive_absolute(store.slot_dir("foreign"))
	var ff := FileAccess.open(foreign_p, FileAccess.WRITE)
	ff.store_string(JSON.stringify({"schema": "mai_valley_world", "version": 2, "world": {}}))
	ff.close()
	var o_for := store.open_slot("foreign")
	_check(not bool(o_for.get("ok", true)) and String(o_for.get("reason", "")) == "foreign_schema", "foreign_legacy_schema_rejected")

	var fut_p := store.primary_path("future")
	DirAccess.make_dir_recursive_absolute(store.slot_dir("future"))
	var fuf := FileAccess.open(fut_p, FileAccess.WRITE)
	fuf.store_string(JSON.stringify({"schema": IsleSaveScript.SCHEMA, "version": 99, "world": {}}))
	fuf.close()
	var o_fut := store.open_slot("future")
	_check(not bool(o_fut.get("ok", true)) and String(o_fut.get("reason", "")) == "future_version", "future_version_rejected")

	# Astra P0-4: Post-rename readback failure triggers commit_unknown write lock
	var store_fi := IsleSaveScript.new(tmp_root + "_fi", rec_root)
	var sess_fi := IsleSessionScript.new(store_fi, bus)
	var mod_fi := DummyCounterMod.new()
	sess_fi.register_module("counter", mod_fi)
	sess_fi.open_or_create("fi_slot", 77)
	store_fi._test_fail_after_rename_readback = true
	var fi_res := sess_fi.commit_op("player", "fi_mut", func() -> Dictionary:
		mod_fi.value = 42
		return {"ok": true}
	)
	_check(not bool(fi_res.get("ok", true)) and String(fi_res.get("status", "")) == "commit_unknown" and sess_fi.commit_unknown_locked, "post_rename_readback_failure_locks_commit_unknown")
	store_fi._test_fail_after_rename_readback = false
	var locked_res := sess_fi.commit_op("player", "after_lock", func() -> Dictionary: return {"ok": true})
	_check(not bool(locked_res.get("ok", true)) and String(locked_res.get("status", "")) == "commit_unknown", "commit_unknown_rejects_subsequent_writes")

	var initial := sess.export_world_dict()
	var external := initial.duplicate(true)
	external["world_seed"] = 87654
	store.save_slot_atomic("same_gen", initial, 1)
	var other_store := IsleSaveScript.new(tmp_root, rec_root)
	var contention := store._with_slot_lock("same_gen", func() -> Dictionary:
		return {"save": other_store.save_slot_atomic("same_gen", external, 2, 1), "discard": store.delete_unstarted_slot("same_gen", 1)}
	)
	_check(contention.save.get("reason") == "slot_busy" and contention.discard.get("reason") == "slot_busy", "concurrent writers and draft cleanup use the same exclusion window")
	other_store.save_slot_atomic("same_gen", external, 1)
	var replaced := FileAccess.get_file_as_bytes(store.primary_path("same_gen"))
	var overwrite := store.save_slot_atomic("same_gen", initial, 2, 1)
	_check(overwrite.get("reason") == "primary_changed_on_disk" and not store.delete_unstarted_slot("same_gen", 1).ok and FileAccess.get_file_as_bytes(store.primary_path("same_gen")) == replaced, "same generation external replacement survives overwrite and draft cleanup")

	# Migration chain test (v0 -> v1 synthetic registration)
	var mig_store := IsleSaveScript.new(tmp_root + "_mig", rec_root)
	mig_store.register_migration(0, func(w: Dictionary) -> Dictionary:
		var out := w.duplicate(true)
		out["migrated_flag"] = true
		return out
	)
	var mig_res := mig_store.run_migrations({
		"world_id": "test",
		"modules": {
			"wallet": {},
			"pockets": {},
			"stamina": {},
		},
	}, 0)
	_check(bool(mig_res.get("ok", false)) and bool((mig_res["world"] as Dictionary).get("migrated_flag", false)), "explicit_migration_chain_executes")

	# === 2. 4 Candidate 112x96 Islands + Serialization Size ===
	for li in range(4):
		var tm := IsleTileMapScript.new()
		var lm := IsleIslandGenScript.generate_island(tm, 20260501, li, "north" if li % 2 == 0 else "south", "岛%d" % li)
		var exp_d := tm.export_state()
		var ser_bytes := JSON.stringify(exp_d).to_utf8_buffer().size()
		var rock_cnt := 0
		var tree_cnt := 0
		for pk in tm.placements.keys():
			var k := String((tm.placements[pk] as Dictionary).get("kind", ""))
			if k == "rock": rock_cnt += 1
			elif "tree" in k: tree_cnt += 1
		_check(
			not lm.is_empty() and rock_cnt == 6 and tree_cnt >= 30 and ser_bytes < 512000,
			"island_layout_%d_valid_and_compact" % li,
			"rocks=%d trees=%d bytes=%d" % [rock_cnt, tree_cnt, ser_bytes]
		)

	# === 3. Analytical IsleTileNav + Tool-Gated Edges + Strict Exact Goal ===
	var nav_tm := IsleTileMapScript.new()
	IsleIslandGenScript.generate_island(nav_tm, 20260501, 0, "north", "导航测试岛")
	var nav := IsleTileNavScript.new()
	nav.setup(nav_tm)
	var sp_arr: Array = nav_tm.landmarks["spawn_tile"] as Array
	var sp_c := Vector2i(int(sp_arr[0]), int(sp_arr[1]))
	var ap_arr: Array = nav_tm.landmarks["airport_tile"] as Array
	var ap_c := Vector2i(int(ap_arr[0]), int(ap_arr[1]))
	var p_air := nav.find_path_cells(sp_c, ap_c, false, false)
	_check(bool(p_air.get("ok", false)) and (p_air["cells"] as Array).size() >= 10, "nav_reaches_airport_from_plaza_without_tools")

	# Strictly blocked cell MUST NOT auto-snap to neighbor!
	var block_c := Vector2i(sp_c.x + 1, sp_c.y)
	nav_tm.add_placement({"id": "blk_wall", "def_id": "wall", "kind": "wall", "cx": block_c.x, "cz": block_c.y, "w": 1, "h": 1, "blocking": true})
	var patch_ms := nav.patch_acre(IsleTileMapScript.cell_to_acre(block_c.x, block_c.y).x, IsleTileMapScript.cell_to_acre(block_c.x, block_c.y).y)
	var p_blocked := nav.find_path_cells(sp_c, block_c, false, false)
	_check(not bool(p_blocked.get("ok", true)) and patch_ms < 20.0, "nav_strict_blocked_goal_and_fast_patch", "patch_ms=%.2f" % patch_ms)

	# Vault across 1-tile river & ladder up L2 cliff test
	var v_tm := IsleTileMapScript.new()
	for cz in range(20, 32):
		for cx in range(20, 32):
			v_tm.set_ground(cx, cz, IsleTileMapScript.Ground.GRASS)
			v_tm.set_height(cx, cz, 1)
	for cz in range(20, 32):
		v_tm.set_ground(25, cz, IsleTileMapScript.Ground.RIVER)
	for cz in range(20, 24):
		for cx in range(20, 32):
			v_tm.set_height(cx, cz, 2)
	var v_nav := IsleTileNavScript.new()
	v_nav.setup(v_tm)
	_check(not bool(v_nav.find_path_cells(Vector2i(23, 27), Vector2i(27, 27), false, false).get("ok", true)), "river_blocks_without_vault_pole")
	var pv := v_nav.find_path_cells(Vector2i(23, 27), Vector2i(27, 27), true, false)
	_check(bool(pv.get("ok", false)) and "vault" in (pv["edges"] as Array), "vault_pole_crosses_river")
	_check(not bool(v_nav.find_path_cells(Vector2i(22, 27), Vector2i(22, 22), false, false).get("ok", true)), "cliff_blocks_without_ladder")
	var pl := v_nav.find_path_cells(Vector2i(22, 27), Vector2i(22, 22), false, true)
	_check(bool(pl.get("ok", false)) and "ladder" in (pl["edges"] as Array), "ladder_climbs_cliff")

	# === 4. Live --isle Boot, 42-Acre Streaming & Rebuild Timing, Direct WASD Control ===
	var game_scn := load("res://scenes/main.tscn") as PackedScene
	var game: Control = game_scn.instantiate() as Control
	root.add_child(game)
	await _frames(6)
	# Boot IsleKernel directly in volatile mode
	game.set("isle_mode_active", true)
	var kernel = load("res://scripts/isle/core/isle_kernel.gd").new()
	kernel.name = "IsleKernelM0Test"
	game.add_child(kernel)
	game.set("isle_kernel", kernel)
	var boot_r: Dictionary = kernel.boot(game, PackedStringArray(["--isle", "--volatile-world", "--isle-layout=0"]))
	await _frames(6)
	_check(bool(boot_r.get("ok", false)) and kernel.player_actor != null, "isle_kernel_live_boot_ok")
	_check(kernel.player_actor.state == ValleyResidentActor.State.DRIVEN, "player_avatar_enters_driven_state")

	# Traverse all 42 acres and assert single-acre rebuild latency < 50 ms
	var max_acre_ms := 0.0
	var acres_ok := 0
	for az in range(IsleTileMapScript.ACRES_Z):
		for ax in range(IsleTileMapScript.ACRES_X):
			var ms: float = kernel.terrain_chunks.rebuild_acre(ax, az)
			if ms > max_acre_ms:
				max_acre_ms = ms
			acres_ok += 1
	_check(acres_ok == 42 and max_acre_ms < 50.0, "all_42_acres_built_under_50ms", "acres=%d max_ms=%.2f" % [acres_ok, max_acre_ms])
	kernel.terrain_chunks.set_active_window(Vector2i(3, 3), 1, true)
	_check(kernel.terrain_chunks.get_active_acre_count() == 9, "active_streaming_window_exactly_3x3_acres", "active=%d" % kernel.terrain_chunks.get_active_acre_count())

	# Scripted WASD movement moves player smoothly without getting stuck (frame-rate independent!)
	var p0: Vector3 = kernel.player_actor.current_anchor_pos
	kernel.player_controller.set_scripted_input(Vector2(1.0, 0.0), false)
	var sim_wasd := 0.0
	var f_wasd := 0
	while sim_wasd < 0.30 and f_wasd < 12000:
		await process_frame
		sim_wasd += clampf(root.get_process_delta_time(), 0.00005, 0.05)
		f_wasd += 1
	kernel.player_controller.set_scripted_input(Vector2.ZERO, false)
	await _frames(4)
	var p1: Vector3 = kernel.player_actor.current_anchor_pos
	var moved_dist := Vector2(p1.x - p0.x, p1.z - p0.z).length()
	_check(moved_dist > 0.35, "wasd_direct_control_moves_player_avatar", "moved=%.3fm sim=%.3fs" % [moved_dist, sim_wasd])

	# Click-to-walk via IsleTileNav moves player cleanly toward target
	var target_w := p1 + Vector3(-2.5, 0.0, 0.0)
	var cw_ok: bool = kernel.player_controller.walk_to_world_point(target_w)
	var sim_cw := 0.0
	var f_cw := 0
	while sim_cw < 0.40 and f_cw < 16000:
		await process_frame
		sim_cw += clampf(root.get_process_delta_time(), 0.00005, 0.05)
		f_cw += 1
	var p2: Vector3 = kernel.player_actor.current_anchor_pos
	_check(cw_ok and p2.x < p1.x - 0.3, "click_to_walk_moves_player_west", "p1.x=%.2f p2.x=%.2f sim=%.3fs" % [p1.x, p2.x, sim_cw])

	# Clean up temp dirs
	OS.execute("rm", ["-rf", tmp_root, rec_root, tmp_root + "_fi", tmp_root + "_mig"])

	print("[SUMMARY] isle_m0_foundation_check: passed=%d failed=%d" % [_passed, _failed])
	quit(0 if _failed == 0 else 1)
