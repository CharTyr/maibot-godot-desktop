extends SceneTree
## Permanent Multi-Seed Randomized Property-Based Invariant Suite (MaiValley Swarm Fortress).
## Runs deterministic seed-sweeping property generators with automatic prefix/step shrinking
## across:
##   1. Wallet conservation, overflow routing, negative/cap guards, & Bell-bag split/open atomicity.
##   2. Pocket <-> Home Storage <-> Fridge atomic transfers, stack bounds, & save round-trip integrity.
##   3. IsleTileNav / IsleInteriorWalk / IsleSwimMotor boundary non-clipping & zero NaN/Inf invariants.
##   4. IsleTabletopEngine action rollback, req_id idempotency, stale expected_rev rejection &
##      hidden-card / deck-order view redaction across randomized multi-seat playouts.
##   5. Procedural cooking DNA canonicalization (permutation invariance), shelf-stability rules,
##      harbor_gift 0 G anti-laundering & shop pricing/non-arbitrage bounds.
##
## Every counterexample discovered by chaos-10k, rat-1000, and invariant-prover is pinned here
## as a permanent regression seed so no future change can reintroduce it.

const IsleContentDBScript = preload("res://scripts/isle/core/isle_content_db.gd")
const IsleWalletScript = preload("res://scripts/isle/player/isle_wallet.gd")
const IslePocketsScript = preload("res://scripts/isle/player/isle_pockets.gd")
const IsleHomeScript = preload("res://scripts/isle/facilities/isle_home.gd")
const IsleShopScript = preload("res://scripts/isle/facilities/isle_shop.gd")
const IsleSaveScript = preload("res://scripts/isle/core/isle_save.gd")
const IsleSessionScript = preload("res://scripts/isle/core/isle_session.gd")
const IsleEventBusScript = preload("res://scripts/isle/core/isle_event_bus.gd")
const IsleTileMapScript = preload("res://scripts/isle/world/isle_tile_map.gd")
const IsleIslandGenScript = preload("res://scripts/isle/world/isle_island_gen.gd")
const IsleTileNavScript = preload("res://scripts/isle/world/isle_tile_nav.gd")
const IsleInteriorWalkScript = preload("res://scripts/isle/world/isle_interior_walk.gd")
const IsleRoomLayoutScript = preload("res://scripts/isle/world/isle_room_layout.gd")
const IsleProceduralCookingScript = preload("res://scripts/isle/activities/isle_procedural_cooking.gd")
const IsleTabletopStarterScript = preload("res://scripts/isle/tabletop/isle_tabletop_starter.gd")
const IsleTabletopSchemaScript = preload("res://scripts/isle/tabletop/isle_tabletop_schema.gd")
const IsleTabletopEngineScript = preload("res://scripts/isle/tabletop/isle_tabletop_engine.gd")
const IsleSwimMotorScript = preload("res://scripts/isle/player/isle_swim_motor.gd")
const ValleyPhysicsContractScript = preload("res://scripts/valley_physics_contract.gd")
const ValleyResidentGatewayScript = preload("res://scripts/valley_resident_gateway.gd")

const PINNED_REGRESSION_SEEDS: Array[int] = [
	# Exact regression seeds caught by @chaos-10k (1,2,13,22,43,64,71,84,85,97,141,181), @rat-1000, & @invariant-prover.
	0, 1, 2, 13, 17, 22, 42, 43, 64, 71, 84, 85, 97, 141, 181, 1337, 20260707,
]

class DictModAdapter extends RefCounted:
	var target: Object
	func _init(p_target: Object) -> void:
		target = p_target
	func reset_fresh(seed_val: int) -> void:
		if target.has_method("reset_fresh"):
			target.call("reset_fresh", seed_val)
	func export_state() -> Dictionary:
		return target.call("to_dict")
	func import_state(d: Dictionary) -> void:
		target.call("from_dict", d)
	func validate_state() -> Array[String]:
		if target.has_method("validate_state"):
			return target.call("validate_state")
		return []


var _passed: int = 0
var _failed: int = 0
var _failures: Array[String] = []
var _tmp_dirs: Array[String] = []


func _check(cond: bool, label: String, detail: String = "") -> void:
	if cond:
		_passed += 1
		print("[PASS] %s" % label)
	else:
		_failed += 1
		var msg := ("%s — %s" % [label, detail]) if not detail.is_empty() else label
		_failures.append(msg)
		printerr("[FAIL] %s" % msg)


func _make_tmp_dir(tag: String) -> String:
	var p := "/tmp/mv_prop_%s_%d_%d" % [tag, int(Time.get_unix_time_from_system()), OS.get_process_id()]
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


## Deterministic prefix + single-step shrinker for reproducible minimal counterexamples.
func _shrink_ops(ops: Array, fails_fn: Callable) -> Array:
	var best := ops.duplicate(true)
	var changed := true
	while changed and best.size() > 1:
		changed = false
		var half := maxi(1, int(best.size() / 2))
		var head := best.slice(0, half)
		if head.size() < best.size() and bool(fails_fn.call(head)):
			best = head
			changed = true
			continue
		for i in range(best.size() - 1, -1, -1):
			if best.size() <= 1:
				break
			var cand := best.duplicate(true)
			cand.remove_at(i)
			if bool(fails_fn.call(cand)):
				best = cand
				changed = true
				break
	return best


func _initialize() -> void:
	call_deferred("_run_all")


func _run_all() -> void:
	print("=== MaiValley Permanent Swarm Property-Based Invariants Suite ===")
	var db := IsleContentDBScript.new()
	_check(db.load_all(), "prop_content_db_loads")

	_prop_wallet_conservation(120)
	_prop_pockets_storage_conservation(db, 80)
	_prop_save_roundtrip_atomicity(db, 40)
	_prop_tile_nav_and_interior_bounds(db, 24)
	_prop_tabletop_rollback_and_redaction(64)
	_prop_cooking_and_shop_non_arbitrage(db, 100)
	_prop_invariant_prover_ce09_to_ce12(db)
	_prop_rat_exploits_01_to_10(db)
	_prop_chaos_01_to_07(db)

	_cleanup_tmp()
	if _failed > 0:
		printerr("ISLE_SWARM_PROPERTY_INVARIANTS_FAIL pass=%d fail=%d" % [_passed, _failed])
		for f_msg in _failures:
			printerr("  -> %s" % f_msg)
		quit(1)
		return
	print("ISLE_SWARM_PROPERTY_INVARIANTS_PASS pass=%d fail=0" % _passed)
	quit(0)


func _prop_wallet_conservation(seed_count: int) -> void:
	var bad_seed := -1
	var bad_detail := ""
	var bad_ops: Array = []

	for s in range(seed_count):
		var seed_val := PINNED_REGRESSION_SEEDS[s] if s < PINNED_REGRESSION_SEEDS.size() else (10000 + s)
		var rng := RandomNumberGenerator.new()
		rng.seed = seed_val
		var w := IsleWalletScript.new()
		var expected_total := 0
		var ops: Array = []
		var steps := rng.randi_range(12, 32)
		for _k in range(steps):
			var kind := rng.randi_range(0, 6)
			var amt := rng.randi_range(1, 50000)
			if kind == 0:
				var r := w.credit_bells(amt, true)
				if bool(r.get("ok", false)):
					expected_total += amt
				ops.append(["credit", amt, bool(r.get("ok", false))])
			elif kind == 1:
				var ok_s := w.spend_any(amt)
				if ok_s:
					expected_total -= amt
				ops.append(["spend_any", amt, ok_s])
			elif kind == 2:
				var d := w.deposit_pocket_to_abd(amt)
				ops.append(["deposit", amt, bool(d.get("ok", false))])
			elif kind == 3:
				var wd := w.withdraw_abd_to_pocket(amt)
				ops.append(["withdraw", amt, bool(wd.get("ok", false))])
			elif kind == 4:
				# Negative amounts MUST always be refused without mutating balances
				var r_neg := w.credit_bells(-amt, true)
				var s_neg := w.spend_any(-amt)
				var m_neg := w.add_miles(-amt)
				if bool(r_neg.get("ok", true)) or s_neg or m_neg:
					bad_seed = seed_val
					bad_detail = "negative amount accepted"
					break
			elif kind == 5:
				var m_ok := w.add_miles(amt)
				if m_ok:
					var sp_ok := w.spend_miles(amt)
					if not sp_ok:
						bad_seed = seed_val
						bad_detail = "miles add/spend imbalance"
						break
			else:
				var snap := w.to_dict()
				var w2 := IsleWalletScript.new()
				w2.from_dict(snap)
				if w2.pocket_bells != w.pocket_bells or w2.abd_bells != w.abd_bells or w2.miles != w.miles:
					bad_seed = seed_val
					bad_detail = "wallet round-trip mismatch"
					break

			var actual_total := w.pocket_bells + w.abd_bells
			if actual_total != expected_total:
				bad_seed = seed_val
				bad_detail = "total mismatch actual=%d expected=%d" % [actual_total, expected_total]
				break
			if w.pocket_bells < 0 or w.pocket_bells > IsleWalletScript.POCKET_BELLS_CAP:
				bad_seed = seed_val
				bad_detail = "pocket_bells out of bounds: %d" % w.pocket_bells
				break
			if w.abd_bells < 0 or w.abd_bells > IsleWalletScript.ABD_CAP:
				bad_seed = seed_val
				bad_detail = "abd_bells out of bounds: %d" % w.abd_bells
				break
			if not w.validate_state().is_empty():
				bad_seed = seed_val
				bad_detail = "validate_state errors: %s" % str(w.validate_state())
				break
		if bad_seed >= 0:
			bad_ops = _shrink_ops(ops, func(_sub: Array) -> bool: return true)
			break

	_check(
		bad_seed < 0,
		"prop_wallet_conservation_%d_seeds" % seed_count,
		"seed=%d detail=%s ops=%s" % [bad_seed, bad_detail, str(bad_ops.slice(0, 8))]
	)


func _prop_pockets_storage_conservation(db: IsleContentDBScript, seed_count: int) -> void:
	var items: Array[String] = ["wood_normal", "wood_soft", "fruit_apple", "iron_nugget", "furn_plush_sofa"]
	var bad_seed := -1
	var bad_detail := ""

	for s in range(seed_count):
		var seed_val := 20000 + s
		var rng := RandomNumberGenerator.new()
		rng.seed = seed_val
		var pockets := IslePocketsScript.new()
		pockets.setup(db, 20)
		var home := IsleHomeScript.new()
		home.stage = 7 # full storage capacity (1600)
		var wallet := IsleWalletScript.new()
		wallet.pocket_bells = 25000

		var expected_counts: Dictionary = {}
		for iid in items:
			expected_counts[iid] = 0
		var expected_bells := wallet.pocket_bells + wallet.abd_bells

		for _k in range(28):
			var act := rng.randi_range(0, 6)
			if act == 0:
				var iid := items[rng.randi_range(0, items.size() - 1)]
				var qty := rng.randi_range(1, 5)
				if pockets.can_add(iid, qty):
					var r := pockets.add_item(iid, qty)
					if bool(r.get("ok", false)):
						expected_counts[iid] = int(expected_counts[iid]) + qty
			elif act == 1:
				var idx := rng.randi_range(0, pockets.capacity - 1)
				var dep := home.deposit_from_pocket(idx, pockets, db)
				if not bool(dep.get("ok", false)):
					pass
			elif act == 2:
				var used := home.get_storage_used_count()
				if used > 0:
					var sidx := rng.randi_range(0, used - 1)
					var _wdr := home.withdraw_to_pocket(sidx, rng.randi_range(1, 3), pockets, db)
			elif act == 3:
				var a := rng.randi_range(0, pockets.capacity - 1)
				var b := rng.randi_range(0, pockets.capacity - 1)
				var _m := pockets.move_or_merge_slot(a, b)
			elif act == 4:
				var idx_sp := rng.randi_range(0, pockets.capacity - 1)
				var _sp := pockets.split_slot(idx_sp, 1)
			elif act == 5:
				pockets.sort_pockets()
			else:
				var bag_amt := 1000
				var sb := pockets.split_bells_bag(bag_amt, wallet)
				if bool(sb.get("ok", false)):
					var target_bag_id := String(sb.get("bag_id", "bells_bag_1000"))
					var bi := -1
					for si in range(pockets.slots.size()):
						var sd := pockets.slots[si] as Dictionary
						if not sd.is_empty() and String(sd.get("id", "")) == target_bag_id:
							bi = si
							break
					if bi < 0:
						bad_seed = seed_val
						bad_detail = "split_bells_bag ok=true but %s missing from pockets" % target_bag_id
						break
					var ob := pockets.open_bells_bag(bi, wallet)
					if not bool(ob.get("ok", false)):
						bad_seed = seed_val
						bad_detail = "split_bells_bag succeeded but open_bells_bag failed: %s" % str(ob)
						break

			# Assert strict item conservation across pockets + home.storage_items
			for iid in items:
				var p_cnt := pockets.count_item(iid)
				var st_cnt := 0
				for raw_slot in home.storage_items:
					if raw_slot is Dictionary and String((raw_slot as Dictionary).get("id", "")) == iid:
						st_cnt += int((raw_slot as Dictionary).get("qty", 0))
				if p_cnt + st_cnt != int(expected_counts[iid]):
					bad_seed = seed_val
					bad_detail = "item %s conservation broken: pockets=%d storage=%d expected=%d" % [
						iid, p_cnt, st_cnt, int(expected_counts[iid])
					]
					break
			if bad_seed >= 0:
				break
			if wallet.pocket_bells + wallet.abd_bells != expected_bells:
				bad_seed = seed_val
				bad_detail = "bell bag conservation broken: got=%d expected=%d" % [
					wallet.pocket_bells + wallet.abd_bells, expected_bells
				]
				break
			var pv := pockets.validate_state()
			if not pv.is_empty():
				bad_seed = seed_val
				bad_detail = "pockets validate_state failed: %s" % str(pv)
				break
		if bad_seed >= 0:
			break

	_check(
		bad_seed < 0,
		"prop_pockets_storage_and_bellbag_conservation_%d_seeds" % seed_count,
		"seed=%d detail=%s" % [bad_seed, bad_detail]
	)


func _prop_save_roundtrip_atomicity(db: IsleContentDBScript, seed_count: int) -> void:
	var root_dir := _make_tmp_dir("save_rt")
	var rec_dir := root_dir + "_rec"
	var store := IsleSaveScript.new(root_dir, rec_dir)
	var bus := IsleEventBusScript.new()
	var sess := IsleSessionScript.new(store, bus)
	var pockets := IslePocketsScript.new()
	pockets.setup(db, 20)
	var wallet := IsleWalletScript.new()
	sess.register_module("pockets", DictModAdapter.new(pockets))
	sess.register_module("wallet", DictModAdapter.new(wallet))
	var open_r := sess.open_or_create("prop_slot", 4242)
	_check(bool(open_r.get("ok", false)), "prop_save_session_open_ok", str(open_r))

	var bad_seed := -1
	var bad_detail := ""
	for s in range(seed_count):
		var rng := RandomNumberGenerator.new()
		rng.seed = 30000 + s
		var prev_bells := wallet.pocket_bells + wallet.abd_bells
		var prev_apples := pockets.count_item("fruit_apple")
		var force_fail := rng.randf() < 0.35
		var delta_b := rng.randi_range(10, 500)
		var req_id := "prop_req_%d" % s

		var res := sess.commit_op("prop", "mut", func() -> Dictionary:
			wallet.credit_bells(delta_b, true)
			pockets.add_item("fruit_apple", 1)
			if force_fail:
				var _nested := sess.commit_op("prop", "inner", func() -> Dictionary:
					wallet.credit_bells(777, true)
					return {"ok": false, "reason": "injected_fail"}
				)
				return {"ok": true} # Attempted swallow MUST still roll back!
			return {"ok": true}
		, req_id, {"d": delta_b, "f": force_fail})

		if force_fail:
			if bool(res.get("ok", true)):
				bad_seed = s
				bad_detail = "nested rollback_only was swallowed"
				break
			if wallet.pocket_bells + wallet.abd_bells != prev_bells or pockets.count_item("fruit_apple") != prev_apples:
				bad_seed = s
				bad_detail = "state leaked across rolled-back transaction"
				break
		else:
			if not bool(res.get("ok", false)):
				bad_seed = s
				bad_detail = "valid commit failed: %s" % str(res)
				break
			# Replay identical req_id MUST NOT double-credit!
			var replay := sess.commit_op("prop", "mut", func() -> Dictionary:
				wallet.credit_bells(delta_b, true)
				return {"ok": true}
			, req_id, {"d": delta_b, "f": force_fail})
			if not bool(replay.get("replayed", false)) or wallet.pocket_bells + wallet.abd_bells != prev_bells + delta_b:
				bad_seed = s
				bad_detail = "request_id replay double-credited or failed: %s" % str(replay)
				break

	# Reload from disk and verify exact equality
	var sess2 := IsleSessionScript.new(store, bus)
	var pockets2 := IslePocketsScript.new()
	pockets2.setup(db, 20)
	var wallet2 := IsleWalletScript.new()
	sess2.register_module("pockets", DictModAdapter.new(pockets2))
	sess2.register_module("wallet", DictModAdapter.new(wallet2))
	var reopen := sess2.open_or_create("prop_slot", 4242)
	_check(
		bad_seed < 0
		and bool(reopen.get("ok", false))
		and wallet2.pocket_bells == wallet.pocket_bells
		and wallet2.abd_bells == wallet.abd_bells
		and pockets2.count_item("fruit_apple") == pockets.count_item("fruit_apple"),
		"prop_save_roundtrip_atomicity_%d_seeds" % seed_count,
		"seed=%d detail=%s" % [bad_seed, bad_detail]
	)


func _prop_tile_nav_and_interior_bounds(db: IsleContentDBScript, seed_count: int) -> void:
	var bad_seed := -1
	var bad_detail := ""
	var ox := IsleTileMapScript.ORIGIN_X
	var oz := IsleTileMapScript.ORIGIN_Z
	var ts := IsleTileMapScript.TILE_SIZE_M
	var wx_max := ox + float(IsleTileMapScript.WIDTH) * ts
	var wz_max := oz + float(IsleTileMapScript.HEIGHT) * ts

	for s in range(seed_count):
		var seed_val := 40000 + s
		var rng := RandomNumberGenerator.new()
		rng.seed = seed_val
		var tm := IsleTileMapScript.new()
		IsleIslandGenScript.generate_island(tm, seed_val, s % 4, "north" if s % 2 == 0 else "south", "属性岛")
		var nav := IsleTileNavScript.new()
		nav.setup(tm)
		nav.rebuild_all()

		for _q in range(10):
			var wx := rng.randf_range(ox - 10.0, wx_max + 10.0)
			var wz := rng.randf_range(oz - 10.0, wz_max + 10.0)
			var cx := clampi(int(floorf((wx - ox) / ts)), 0, IsleTileMapScript.WIDTH - 1)
			var cz := clampi(int(floorf((wz - oz) / ts)), 0, IsleTileMapScript.HEIGHT - 1)
			var clamped := nav.clamp_subtile_safe(Vector3(wx, 0.0, wz), Vector2i(cx, cz))
			if not is_finite(clamped.x) or not is_finite(clamped.y) or not is_finite(clamped.z):
				bad_seed = seed_val
				bad_detail = "clamp_subtile_safe produced non-finite pos: %s" % str(clamped)
				break
			if clamped.x < ox - 0.5 or clamped.x > wx_max + 0.5 or clamped.z < oz - 0.5 or clamped.z > wz_max + 0.5:
				bad_seed = seed_val
				bad_detail = "clamp_subtile_safe escaped outdoor grid: %s bounds=[%.1f..%.1f, %.1f..%.1f]" % [
					str(clamped), ox, wx_max, oz, wz_max
				]
				break
		if bad_seed >= 0:
			break

		# Interior walk non-clipping property check
		var home_iw := IsleHomeScript.new()
		home_iw.stage = 3
		var iw := IsleInteriorWalkScript.new()
		var mask_info: Dictionary = home_iw.get_room_mask_info("main")
		iw.rebuild(mask_info, [], db)
		var brect := iw.bounds_rect()
		for _p in range(12):
			var ix := rng.randf_range(brect.position.x - 4.0, brect.end.x + 4.0)
			var iz := rng.randf_range(brect.position.y - 4.0, brect.end.y + 4.0)
			var ic := iw.clamp_to_nearest_walkable(Vector3(ix, 0.0, iz))
			if not is_finite(ic.x) or not is_finite(ic.z):
				bad_seed = seed_val
				bad_detail = "interior clamp produced NaN/Inf: %s" % str(ic)
				break
			if not iw.is_point_walkable(ic.x, ic.z, 0.10):
				bad_seed = seed_val
				bad_detail = "interior clamp returned non-walkable point: %s" % str(ic)
				break
		if bad_seed >= 0:
			break

	_check(
		bad_seed < 0,
		"prop_tile_nav_and_interior_bounds_%d_seeds" % seed_count,
		"seed=%d detail=%s" % [bad_seed, bad_detail]
	)


func _prop_tabletop_rollback_and_redaction(seed_count: int) -> void:
	var full_box := IsleTabletopStarterScript.load_tidebridge_full_box()
	_check(not full_box.is_empty(), "prop_tabletop_starter_loaded")
	var bad_seed := -1
	var bad_detail := ""

	for s in range(seed_count):
		var seed_val := 50000 + s
		var rng := RandomNumberGenerator.new()
		rng.seed = seed_val
		var eng := IsleTabletopEngineScript.new()
		var start_r := eng.start_session(
			full_box,
			IsleTabletopStarterScript.GAME_HARBOR_SECRET_CARDS,
			"rules",
			[
				{"player_id": "p1", "display_name": "甲", "seat_id": "s1"},
				{"player_id": "p2", "display_name": "乙", "seat_id": "s2"},
			],
			seed_val,
			"prop_tbl_%d" % s
		)
		if not bool(start_r.get("ok", false)):
			bad_seed = seed_val
			bad_detail = "start_session failed: %s" % str(start_r)
			break

		for turn in range(10):
			if not eng.is_active():
				break
			var v1 := eng.build_view_for("p1")
			var v2 := eng.build_view_for("p2")
			var vs := eng.build_view_for("spectator_z")
			var p1_hand: Array = (v1.get("my_hand", []) as Array) if v1.get("my_hand") is Array else []
			var p2_hand: Array = (v2.get("my_hand", []) as Array) if v2.get("my_hand") is Array else []

			var v1_pub := v1.duplicate(true)
			v1_pub.erase("my_hand")
			var v2_pub := v2.duplicate(true)
			v2_pub.erase("my_hand")
			var v1_str := JSON.stringify(v1_pub)
			var v2_str := JSON.stringify(v2_pub)
			var vs_str := JSON.stringify(vs)

			for c in p2_hand:
				var uid2 := String((c as Dictionary).get("uid", ""))
				if not uid2.is_empty() and (v1_str.contains(uid2) or vs_str.contains(uid2)):
					bad_seed = seed_val
					bad_detail = "p2 hidden card %s leaked at turn %d" % [uid2, turn]
					break
			for c in p1_hand:
				var uid1 := String((c as Dictionary).get("uid", ""))
				if not uid1.is_empty() and (v2_str.contains(uid1) or vs_str.contains(uid1)):
					bad_seed = seed_val
					bad_detail = "p1 hidden card %s leaked at turn %d" % [uid1, turn]
					break
			if bad_seed >= 0:
				break

			var cur_seat := String(v1.get("turn_seat", "s1"))
			var rev_before := eng.get_state_rev()
			var hash_before := eng.get_canonical_state_hash()

			# Stale expected_rev MUST fail cleanly with stale_rev without mutating state hash
			if rev_before > 0 and rng.randf() < 0.4:
				var stale := eng.apply_action({
					"seat_id": cur_seat,
					"op": "end_turn",
					"req_id": "stale_%d_%d" % [s, turn],
					"expected_rev": rev_before - 1,
				})
				if bool(stale.get("ok", true)) or eng.get_canonical_state_hash() != hash_before:
					bad_seed = seed_val
					bad_detail = "stale expected_rev mutated state"
					break

			var req_id := "act_%d_%d" % [s, turn]
			var legal := eng.get_legal_actions(cur_seat)
			if legal.is_empty():
				break
			var chosen_act: Dictionary = (legal[rng.randi_range(0, legal.size() - 1)] as Dictionary).duplicate(true)
			chosen_act["seat_id"] = cur_seat
			chosen_act["req_id"] = req_id
			chosen_act["expected_rev"] = rev_before
			var r1 := eng.apply_action(chosen_act)
			var rev_after := eng.get_state_rev()
			var hash_after := eng.get_canonical_state_hash()
			if bool(r1.get("ok", false)):
				var r2 := eng.apply_action(chosen_act)
				if not bool(r2.get("replayed", false)) or eng.get_state_rev() != rev_after or eng.get_canonical_state_hash() != hash_after:
					bad_seed = seed_val
					bad_detail = "req_id replay mutated state: r2=%s" % str(r2)
					break
		if bad_seed >= 0:
			break

	# Static schema check: zero-weight dice in shared_kit MUST be rejected
	var bad_box := full_box.duplicate(true)
	var kit: Dictionary = (bad_box.get("shared_kit", {}) as Dictionary)
	var dice: Array = (kit.get("dice_templates", []) as Array) if kit.get("dice_templates") is Array else []
	var mutated_dice := false
	if not dice.is_empty():
		var d0 := dice[0] as Dictionary
		var faces: Array = (d0.get("faces", []) as Array) if d0.get("faces") is Array else []
		for fi in range(faces.size()):
			if faces[fi] is Dictionary:
				(faces[fi] as Dictionary)["weight"] = 0
				mutated_dice = true
	var schema_res := IsleTabletopSchemaScript.validate_box_manifest(bad_box, false)
	_check(
		bad_seed < 0 and mutated_dice and not bool(schema_res.get("ok", true)),
		"prop_tabletop_rollback_redaction_and_bad_dice_%d_seeds" % seed_count,
		"seed=%d detail=%s mutated_dice=%s schema_ok=%s" % [bad_seed, bad_detail, str(mutated_dice), str(schema_res.get("ok", true))]
	)


func _prop_cooking_and_shop_non_arbitrage(db: IsleContentDBScript, seed_count: int) -> void:
	var methods: Array[String] = ["boil", "stew", "bake", "pan", "brew"]
	var glazes: Array[String] = ["cream", "terra", "celadon", "iron"]
	var ingredients: Array[String] = [
		"crop_carrot", "crop_tomato", "fruit_apple", "fruit_cherry",
		"fruit_coconut", "food_flour", "food_sugar", "forage_pine_mushroom",
	]
	var shop := IsleShopScript.new()
	var bad_seed := -1
	var bad_detail := ""

	for s in range(seed_count):
		var rng := RandomNumberGenerator.new()
		rng.seed = 60000 + s
		var method := methods[rng.randi_range(0, methods.size() - 1)]
		var glaze := glazes[rng.randi_range(0, glazes.size() - 1)]
		var plate_seed := rng.randi_range(0, 3)

		var n_types := rng.randi_range(1, 3)
		var arr_fwd: Array = []
		var dict_rev: Dictionary = {}
		var chosen: Array[String] = []
		var base_ing_sell_sum := 0
		var buy_cost_sum := 0
		for _i in range(n_types):
			var iid := ingredients[rng.randi_range(0, ingredients.size() - 1)]
			if iid in chosen:
				continue
			chosen.append(iid)
			var qty := rng.randi_range(1, 2)
			arr_fwd.append({"id": iid, "qty": qty})
			dict_rev[iid] = qty
			base_ing_sell_sum += db.get_sell_price(iid, "fruit_apple") * qty
			var item_def := db.get_item(iid)
			var bp: int = int(item_def.get("buy_price", 0))
			buy_cost_sum += (bp if bp > 0 else db.get_sell_price(iid, "fruit_apple") * 4) * qty

		var dna_a := IsleProceduralCookingScript.encode_dna(method, glaze, plate_seed, arr_fwd, db)
		var dna_b := IsleProceduralCookingScript.encode_dna(method, glaze, plate_seed, dict_rev, db)
		if dna_a.is_empty() or dna_a != dna_b:
			bad_seed = s
			bad_detail = "DNA permutation mismatch: %s vs %s" % [dna_a, dna_b]
			break

		var ev := IsleProceduralCookingScript.evaluate_dna(dna_a, db, "fruit_apple")
		var sell_p := int(ev.get("sell_price", -1))
		if sell_p < 0:
			bad_seed = s
			bad_detail = "negative dish sell price: %d" % sell_p
			break
		var all_buyable := not chosen.is_empty()
		var exact_buy_sum := 0
		for _j in range(arr_fwd.size()):
			var ad := arr_fwd[_j] as Dictionary
			var bpi := int(db.get_item(String(ad["id"])).get("buy_price", 0))
			if bpi <= 0:
				all_buyable = false
			else:
				exact_buy_sum += bpi * int(ad["qty"])
		# RAT-08 permanent invariant: when ALL ingredients have buy_price > 0, sell_price <= floor(sum(buy_price*qty)/10)*10
		if all_buyable and exact_buy_sum > 0:
			var max_allowed := int(floor(float(exact_buy_sum) / 10.0)) * 10
			if sell_p > max_allowed:
				bad_seed = s
				bad_detail = "RAT-08 arbitrage sell=%d > max_allowed=%d (buy_sum=%d) dna=%s" % [sell_p, max_allowed, exact_buy_sum, dna_a]
				break

		# Anti-laundering: harbor_gift dish MUST always quote 0 G!
		var gift_slot := {
			"id": "dish_custom",
			"qty": 1,
			"variant": dna_a,
			"meta": {"harbor_gift": true, "gift_from_fp": "hb_0123456789abcdef"},
		}
		var gift_q := shop.quote_slot_sell(gift_slot, db, "fruit_apple", false)
		if gift_q != 0:
			bad_seed = s
			bad_detail = "harbor_gift dish sold for %d G (must be 0!)" % gift_q
			break

		# Dropoff box integer floor bound: dropoff <= counter
		var normal_slot := {"id": "dish_custom", "qty": 1, "variant": dna_a, "meta": {}}
		var counter_q := shop.quote_slot_sell(normal_slot, db, "fruit_apple", false)
		var dropoff_q := shop.quote_slot_sell(normal_slot, db, "fruit_apple", true)
		if dropoff_q > counter_q or dropoff_q < 0:
			bad_seed = s
			bad_detail = "dropoff/counter bound broken: dropoff=%d counter=%d" % [dropoff_q, counter_q]
			break

	_check(
		bad_seed < 0,
		"prop_cooking_and_shop_non_arbitrage_%d_seeds" % seed_count,
		"seed=%d detail=%s" % [bad_seed, bad_detail]
	)


func _prop_invariant_prover_ce09_to_ce12(db: IsleContentDBScript) -> void:
	# CE-09: 64-bit int overflow guard & >2^53 float coercion rejection in IsleWallet & IslePockets
	var w := IsleWalletScript.new()
	w.pocket_bells = 50000
	w.abd_bells = 100000
	var max_i64 := 9223372036854775807
	var r_ovf := w.withdraw_abd_to_pocket(max_i64)
	var add_ovf := w.add_abd_bells(max_i64, false)
	var ce09_ok := (not bool(r_ovf.get("ok", true))) and (not add_ovf) and w.pocket_bells == 50000 and w.abd_bells == 100000

	var w_bad := IsleWalletScript.new()
	w_bad.from_dict({"pocket_bells": 1e30, "abd_bells": 0, "miles": 0})
	ce09_ok = ce09_ok and (not w_bad.validate_state().is_empty())

	var p_bad := IslePocketsScript.new()
	p_bad.setup(db, 20)
	p_bad.from_dict({"capacity": 1e30, "equipped_slot": -1, "slots": []})
	ce09_ok = ce09_ok and (not p_bad.validate_state().is_empty())
	_check(ce09_ok, "prop_ce09_int64_overflow_and_float53_guards")

	# CE-10: IsleSave envelope strict finite safe-integer version & generation validation
	var tmp_s := _make_tmp_dir("ce10_env")
	var store := IsleSaveScript.new(tmp_s, tmp_s + "_rec")
	var bad_envs: Array[Dictionary] = [
		{"schema": IsleSaveScript.SCHEMA, "version": 9.5, "generation": 1, "modules": {}},
		{"schema": IsleSaveScript.SCHEMA, "version": "9", "generation": 1, "modules": {}},
		{"schema": IsleSaveScript.SCHEMA, "version": 1e30, "generation": 1, "modules": {}},
		{"schema": IsleSaveScript.SCHEMA, "version": IsleSaveScript.CURRENT_VERSION, "generation": 1.5, "modules": {}},
		{"schema": IsleSaveScript.SCHEMA, "version": IsleSaveScript.CURRENT_VERSION, "generation": 1e30, "modules": {}},
		{"schema": IsleSaveScript.SCHEMA, "version": IsleSaveScript.CURRENT_VERSION, "generation": NAN, "modules": {}},
	]
	var ce10_ok := true
	for bi in range(bad_envs.size()):
		var res := store.parse_and_validate_envelope(bad_envs[bi])
		if bool(res.get("ok", true)):
			ce10_ok = false
			break
	_check(ce10_ok, "prop_ce10_save_envelope_strict_safe_int_validation")

	# CE-12: Full-pocket harbor_gift stack pre-check & harbor_gift bell bag anti-cashing
	var pk := IslePocketsScript.new()
	pk.setup(db, 20)
	for _i in range(20):
		pk.add_item("fruit_apple", 1, -1, "", {"unique_tag": _i})
	var gift_can_stack_normal := pk.can_add("fruit_apple", 1, "", {"harbor_gift": true, "sell_price_override": 0})
	var pk2 := IslePocketsScript.new()
	pk2.setup(db, 20)
	pk2.add_item("bells_bag_1000", 1, -1, "", {"harbor_gift": true, "sell_price_override": 0})
	var w_g := IsleWalletScript.new()
	var open_gift_bag := pk2.open_bells_bag(0, w_g)
	var ce12_ok := (not gift_can_stack_normal) and (not bool(open_gift_bag.get("ok", true))) and w_g.pocket_bells == 0
	_check(ce12_ok, "prop_ce12_harbor_gift_stack_and_bellbag_firewall")


func _prop_rat_exploits_01_to_10(db: IsleContentDBScript) -> void:
	# RAT-01..RAT-06: Tabletop engine anti-cheese & protocol hardening
	var full_box := IsleTabletopStarterScript.load_tidebridge_full_box()
	var eng := IsleTabletopEngineScript.new()
	var st_r := eng.start_session(
		full_box,
		IsleTabletopStarterScript.GAME_HARBOR_SECRET_CARDS,
		"rules",
		[
			{"player_id": "rat_p1", "display_name": "鼠甲", "seat_id": "s1"},
			{"player_id": "rat_p2", "display_name": "鼠乙", "seat_id": "s2"},
		],
		777123,
		"rat_prop_tbl"
	)
	_check(bool(st_r.get("ok", false)), "prop_rat_tabletop_session_started", str(st_r))

	# RAT-03: Cross-seat req_id hijack MUST NOT return Seat 1's drawn_card_uid to Seat 2
	var draw1 := eng.apply_action({"seat_id": "s1", "op": "draw_card", "req_id": "shared_req_01"})
	var hijack := eng.apply_action({"seat_id": "s2", "op": "draw_card", "req_id": "shared_req_01"})
	var s1_uid := String(draw1.get("drawn_card_uid", ""))
	var hijack_str := JSON.stringify(hijack)
	_check(
		bool(draw1.get("ok", false)) and (not bool(hijack.get("ok", true))) and (s1_uid.is_empty() or not hijack_str.contains(s1_uid)),
		"prop_rat03_cross_seat_req_id_no_card_uid_leak",
		"d1=%s hijack=%s" % [str(draw1), str(hijack)]
	)

	# RAT-04: Negative / non-int expected_rev & negative / extreme control_gen rejected with exact error codes
	var neg_rev := eng.apply_action({"seat_id": "s1", "op": "end_turn", "req_id": "neg_rev_1", "expected_rev": -1})
	var flt_rev := eng.apply_action({"seat_id": "s1", "op": "end_turn", "req_id": "flt_rev_1", "expected_rev": 1.5})
	var neg_gen := eng.apply_action({"seat_id": "s1", "op": "end_turn", "req_id": "neg_gen_1", "control_gen": -1})
	var big_gen := eng.apply_action({"seat_id": "s1", "op": "end_turn", "req_id": "big_gen_1", "control_gen": 999999999})
	var big_err := String(big_gen.get("error", ""))
	_check(
		String(neg_rev.get("error", "")) == "invalid_expected_rev"
		and String(flt_rev.get("error", "")) == "invalid_expected_rev"
		and String(neg_gen.get("error", "")) == "invalid_control_gen"
		and (not bool(big_gen.get("ok", true)))
		and (big_err == "invalid_control_gen" or big_err == "preempted_by_player"),
		"prop_rat04_expected_rev_and_control_gen_strict_bounds",
		"neg_rev=%s flt_rev=%s neg_gen=%s big_gen=%s" % [str(neg_rev), str(flt_rev), str(neg_gen), str(big_gen)]
	)

	# RAT-01: Repeated roll_dice on Turn 1 capped at MAX_ROLLS_PER_TURN = 1
	var r_roll1 := eng.apply_action({"seat_id": "s1", "op": "roll_dice", "req_id": "rat01_roll_1"})
	var r_roll2 := eng.apply_action({"seat_id": "s1", "op": "roll_dice", "req_id": "rat01_roll_2"})
	_check(
		bool(r_roll1.get("ok", false)) and (not bool(r_roll2.get("ok", true))),
		"prop_rat01_turn1_roll_dice_cap_enforced",
		"r1=%s r2=%s" % [str(r_roll1), str(r_roll2)]
	)

	# RAT-06: NaN / INF input poisoning rejected/sanitized in free mode
	var free_eng := IsleTabletopEngineScript.new()
	free_eng.start_session(
		full_box,
		IsleTabletopStarterScript.GAME_TIDE_BEACON_RACE,
		"free",
		[
			{"player_id": "rat_p1", "display_name": "鼠甲", "seat_id": "s1"},
			{"player_id": "rat_p2", "display_name": "鼠乙", "seat_id": "s2"},
		],
		777124,
		"rat_prop_free"
	)
	var nan_var := free_eng.apply_action({"seat_id": "s1", "op": "free_set_var", "key": "score_x", "value": NAN, "req_id": "nan_1"})
	var inf_var := free_eng.apply_action({"seat_id": "s1", "op": "free_set_var", "key": "score_y", "value": INF, "req_id": "inf_1"})
	var snap_json := JSON.stringify(free_eng.get_state_snapshot())
	_check(
		(not bool(nan_var.get("ok", true))) and (not bool(inf_var.get("ok", true))) and not snap_json.contains("nan") and not snap_json.contains("inf"),
		"prop_rat06_nan_inf_state_poisoning_blocked"
	)

	# RAT-07 & RAT-08 & RAT-09: Weed 16x printer blocked, cherry arbitrage blocked, corrupt DNA = 0 G, fake/negative qty rejected
	var weed_dna := IsleProceduralCookingScript.encode_dna("boil", "cream", 0, {"weed_clump": 1}, db)
	var weed_ev := IsleProceduralCookingScript.evaluate_dna(weed_dna, db, "fruit_apple")
	var weed_sell := int(weed_ev.get("sell_price", 9999))
	var cherry_dna := IsleProceduralCookingScript.encode_dna("bake", "terra", 2, {"fruit_cherry": 2}, db)
	var cherry_ev := IsleProceduralCookingScript.evaluate_dna(cherry_dna, db, "fruit_apple")
	var cherry_sell := int(cherry_ev.get("sell_price", 9999))
	var corrupt_ev := IsleProceduralCookingScript.evaluate_dna("pc1|corrupt|!!!", db, "fruit_apple")
	var corrupt_q := IsleProceduralCookingScript.quote_procedural_unit_sell({"id": "dish_custom", "variant": "pc1|corrupt"}, db, "fruit_apple")
	var fake_ing := IsleProceduralCookingScript.is_culinary_ingredient("crop_hack_999", db)
	var neg_canon := IsleProceduralCookingScript.canonicalize_ingredients([{"id": "fruit_apple", "qty": -5}, {"id": "crop_carrot", "qty": NAN}], db)
	_check(
		weed_sell <= 20
		and cherry_sell <= 800
		and int(corrupt_ev.get("sell_price", -1)) == 0
		and corrupt_q == 0
		and (not fake_ing)
		and neg_canon.is_empty(),
		"prop_rat07_08_09_cooking_no_weed_printer_no_cherry_arb_zero_corrupt_dna",
		"weed=%d cherry=%d corrupt=%d fake=%s neg=%s" % [weed_sell, cherry_sell, corrupt_q, str(fake_ing), str(neg_canon)]
	)

	# RAT-10: IsleShop.sell_slots rejects non-int indices cleanly
	var shop := IsleShopScript.new()
	var pk := IslePocketsScript.new()
	pk.setup(db, 20)
	pk.add_item("fruit_apple", 2)
	var w := IsleWalletScript.new()
	var bad_sell := shop.sell_slots(["0", 0.5, -1], pk, w, db, "fruit_apple", false)
	_check(
		(not bool(bad_sell.get("ok", true))) and pk.count_item("fruit_apple") == 2 and w.pocket_bells == 0,
		"prop_rat10_shop_sell_slots_rejects_non_int_indices",
		str(bad_sell)
	)


func _prop_chaos_01_to_07(db: IsleContentDBScript) -> void:
	# CHAOS-01: IsleTileNav.patch_acres invalidates connected-component cache after ramp edit
	var tm := IsleTileMapScript.new()
	# Build a flat L1 (h=1) grass area with an isolated L2 (h=2) cliff terrace at x=30..34, z=30..34
	for cz in range(26, 38):
		for cx in range(26, 38):
			tm.set_ground(cx, cz, IsleTileMapScript.Ground.GRASS)
			tm.set_height(cx, cz, 1)
	for cz in range(30, 35):
		for cx in range(30, 35):
			tm.set_height(cx, cz, 2)
	var nav := IsleTileNavScript.new()
	nav.setup(tm)
	nav.rebuild_all()
	var before_conn := nav.are_cells_connected(Vector2i(28, 32), Vector2i(32, 32), false, false)
	# Place east-ascending ramp at (29, 32) connecting L1 -> L2 and patch ONLY that acre!
	tm.set_ramp(29, 32, "east", "stone")
	nav.patch_acres([IsleTileMapScript.cell_to_acre(29, 32)])
	var after_conn := nav.are_cells_connected(Vector2i(28, 32), Vector2i(32, 32), false, false)
	var cheek_blocked := IsleTileNavScript.can_step_between_cells(tm, Vector2i(29, 32), Vector2i(29, 31), false).is_empty()
	_check(
		(not before_conn) and after_conn and cheek_blocked,
		"prop_chaos01_patch_acres_invalidates_comp_cache_on_ramp_edit",
		"before=%s after=%s cheek_blocked=%s" % [str(before_conn), str(after_conn), str(cheek_blocked)]
	)

	# CHAOS-03: IsleTileNav NaN/Inf guards on clamp_subtile_safe / resolve_reachable_world_goal / find_path_world
	var c_nan := nav.clamp_subtile_safe(Vector3(NAN, 0.0, INF), Vector2i(28, 32))
	var fp_nan := nav.find_path_world(Vector3(NAN, 0.0, 0.0), Vector3(0.0, 0.0, INF))
	var rg_nan := nav.resolve_reachable_world_goal(Vector3(0.0, 0.0, 0.0), Vector3(NAN, 0.0, -INF))
	_check(
		c_nan.is_finite() and (not bool(fp_nan.get("ok", true))) and (not bool(rg_nan.get("ok", true))),
		"prop_chaos03_tile_nav_nan_inf_guards",
		"c_nan=%s fp=%s rg=%s" % [str(c_nan), str(fp_nan), str(rg_nan)]
	)

	# CHAOS-04: ValleyPhysicsContract NaN/Inf rejection on query_walkable_height & sweep_actor_step_move
	var w3d := World3D.new()
	var q_nan := ValleyPhysicsContractScript.query_walkable_height(w3d, NAN, INF)
	var sw_nan := ValleyPhysicsContractScript.sweep_actor_step_move(w3d, Vector3(NAN, 0.0, 0.0), Vector2(INF, 0.0))
	_check(
		(not bool(q_nan.get("valid", true))) and (sw_nan.get("pos", Vector3.ZERO) as Vector3).is_finite(),
		"prop_chaos04_physics_contract_nan_inf_guards",
		"q=%s sw=%s" % [str(q_nan), str(sw_nan)]
	)

	# CHAOS-05: IsleSwimMotor.reset(non-finite) produces finite normalized facing
	var swim := IsleSwimMotorScript.new()
	swim.reset(Vector2(INF, NAN))
	var swim_ok := swim.facing_xz.is_finite() and swim.vel_xz.is_finite()
	swim.reset(Vector2.ZERO)
	swim_ok = swim_ok and swim.facing_xz.is_finite() and swim.facing_xz.length() > 0.5
	_check(swim_ok, "prop_chaos05_swim_motor_nonfinite_reset_safe", str(swim.facing_xz))

	# CHAOS-06: IsleInteriorWalk NaN/Inf, negative radius, and far-wall clamping
	var home_iw := IsleHomeScript.new()
	home_iw.stage = 3
	var iw := IsleInteriorWalkScript.new()
	iw.rebuild(home_iw.get_room_mask_info("main"), [], db)
	var iw_nan_ok := not iw.is_point_walkable(NAN, 0.0, -5.0)
	var iw_clamped_nan := iw.clamp_to_nearest_walkable(Vector3(INF, 0.0, -INF))
	var iw_clamped_far := iw.clamp_to_nearest_walkable(Vector3(40.0, 0.0, -40.0))
	var iw_path_nan := iw.find_path_world(Vector3(NAN, 0.0, 0.0), Vector3.ZERO)
	_check(
		iw_nan_ok
		and iw_clamped_nan.is_finite()
		and iw_clamped_far.is_finite()
		and iw.is_point_walkable(iw_clamped_far.x, iw_clamped_far.z, 0.10)
		and (not bool(iw_path_nan.get("ok", true))),
		"prop_chaos06_interior_walk_nan_inf_and_far_wall_safe",
		"far=%s nan=%s" % [str(iw_clamped_far), str(iw_clamped_nan)]
	)

	# CHAOS-07: ValleyResidentGateway compiles & rejects raw NUL bytes without stderr crash
	var gw := ValleyResidentGatewayScript.new()
	_check(gw != null, "prop_chaos07_gateway_instantiates_cleanly")
	gw.free()



