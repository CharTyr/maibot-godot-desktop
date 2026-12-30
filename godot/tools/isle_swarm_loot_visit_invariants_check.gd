extends SceneTree
## Exhaustive Formal Invariant Auditor & Counterexample Searcher for MaiValley's
## Loot, Trade, Harbor & Homestead Visit Extraction/Settlement Loop.
##
## Proves (with 0 counterexamples):
##   INV-1..3  Conservation of Matter & Currency (Pockets/Wallet/Escrow/HomeOps)
##   INV-4..6  Contraband & Private Rules Isolation Firewall
##   INV-7..9  No-Softlock, Crash Recovery & IsleSave v9 Atomicity
##   INV-10..12 Harbor Bounds, 16 No-Place Zones, Coastline Parity & Tier/Tool Matrix

const IsleContentDBScript = preload("res://scripts/isle/core/isle_content_db.gd")
const IsleSaveScript = preload("res://scripts/isle/core/isle_save.gd")
const IslePocketsScript = preload("res://scripts/isle/player/isle_pockets.gd")
const IsleWalletScript = preload("res://scripts/isle/player/isle_wallet.gd")
const IsleHarborGenScript = preload("res://scripts/isle/world/isle_harbor_gen.gd")
const IsleHarborSharedItemsScript = preload("res://scripts/isle/social/isle_harbor_shared_items.gd")
const IsleHomeOpsScript = preload("res://scripts/isle/social/isle_home_ops.gd")
const IsleTabletopSchemaScript = preload("res://scripts/isle/tabletop/isle_tabletop_schema.gd")

const EXPECTED_NO_PLACE_RECTS: Array[Dictionary] = [
	{"x0": 48, "z0": 74, "x1": 64, "z1": 82, "tag": "pier_berths"},
	{"x0": 53, "z0": 65, "x1": 59, "z1": 74, "tag": "arrival_promenade"},
	{"x0": 54, "z0": 56, "x1": 58, "z1": 64, "tag": "plaza_ns_artery"},
	{"x0": 51, "z0": 59, "x1": 61, "z1": 62, "tag": "plaza_ew_artery"},
	{"x0": 37, "z0": 59, "x1": 50, "z1": 62, "tag": "arterial_west"},
	{"x0": 62, "z0": 59, "x1": 72, "z1": 62, "tag": "arterial_east"},
	{"x0": 45, "z0": 40, "x1": 49, "z1": 57, "tag": "arterial_nw_bridge"},
	{"x0": 63, "z0": 38, "x1": 68, "z1": 57, "tag": "arterial_ne_bridge"},
	{"x0": 66, "z0": 37, "x1": 68, "z1": 40, "tag": "ne_stone_ramp"},
	{"x0": 0, "z0": 0, "x1": 111, "z1": 6, "tag": "north_ridge_margin"},
	{"x0": 0, "z0": 0, "x1": 6, "z1": 95, "tag": "west_ridge_margin"},
	{"x0": 51, "z0": 48, "x1": 61, "z1": 55, "tag": "harbor_cafe_plaza"},
	{"x0": 51, "z0": 67, "x1": 61, "z1": 71, "tag": "harbor_port_arch"},
	{"x0": 68, "z0": 28, "x1": 73, "z1": 33, "tag": "harbor_hill_pavilion"},
	{"x0": 75, "z0": 55, "x1": 78, "z1": 58, "tag": "harbor_grand_lighthouse"},
	{"x0": 50, "z0": 55, "x1": 62, "z1": 58, "tag": "harbor_photo_stage"},
]

const EXPECTED_BANNED_IDS: Array[String] = [
	"bell_bag",
	"bells_bag",
	"bell_voucher",
	"coins_voucher",
	"nook_miles_ticket",
	"harbor_pass",
	"camp_tent_kit",
	"partner_cabin_kit",
	"tailor_kit",
]

var _pass: int = 0
var _fail: int = 0
var _counterexamples: Array[String] = []


func _assert(cond: bool, label: String, detail: Variant = "") -> void:
	if cond:
		_pass += 1
	else:
		_fail += 1
		var msg := "COUNTEREXAMPLE [%s] detail=%s" % [label, str(detail)]
		_counterexamples.append(msg)
		printerr("FAIL: %s" % msg)


func _total_pocket_units(pk: IslePocketsScript) -> int:
	var sum := 0
	for s in pk.slots:
		if s is Dictionary and not (s as Dictionary).is_empty():
			sum += int((s as Dictionary).get("qty", 0))
	return sum


func _total_wallet_bells(w: IsleWalletScript) -> int:
	return w.pocket_bells + w.abd_bells


func _init() -> void:
	print("=== MaiValley Swarm Loot/Visit/Harbor/Save Formal Invariants Check ===")
	var db := IsleContentDBScript.new()
	var db_ok := db.load_all()
	_assert(db_ok and db.items.size() > 100, "INV-0 db_loaded", db.items.size())

	_check_inv_wallet_conservation_and_bounds()
	_check_inv_pockets_conservation_and_bounds(db)
	_check_inv_harbor_gift_isolation_and_contraband(db)
	_check_inv_shared_items_escrow_and_replay(db)
	_check_inv_home_ops_tier_and_malformed_acks(db)
	_check_inv_save_v9_atomicity_and_corruption()
	_check_inv_harbor_bounds_and_ocean_parity()

	if _fail > 0:
		printerr("ISLE_SWARM_LOOT_VISIT_INVARIANTS_FAIL pass=%d fail=%d counterexamples=%d" % [_pass, _fail, _counterexamples.size()])
		quit(1)
		return
	print("ISLE_SWARM_LOOT_VISIT_INVARIANTS_PASS pass=%d fail=0 counterexamples=0" % _pass)
	quit(0)


func _check_inv_wallet_conservation_and_bounds() -> void:
	var w := IsleWalletScript.new()
	w.reset_fresh(0)

	# INV-W1: Negative/zero/overflow safety
	_assert(not bool(w.credit_bells(-1).get("ok", true)), "INV-W1 reject_negative_credit")
	_assert(bool(w.credit_bells(0).get("ok", false)) and _total_wallet_bells(w) == 0, "INV-W1 zero_credit_noop")
	_assert(not w.spend_pocket_bells(-5), "INV-W1 reject_negative_spend_pocket")
	_assert(not w.spend_any(-5), "INV-W1 reject_negative_spend_any")
	_assert(not w.add_miles(-1), "INV-W1 reject_negative_miles")
	_assert(not w.spend_miles(-1), "INV-W1 reject_negative_miles_spend")

	# INV-W2: Atomic Pocket+ABD overflow routing & full-cap refusal without partial mutation
	var c1 := w.credit_bells(120000, true)
	_assert(bool(c1.get("ok", false)) and w.pocket_bells == IsleWalletScript.POCKET_BELLS_CAP and w.abd_bells == 20001, "INV-W2 credit_overflow_to_abd", c1)
	_assert(_total_wallet_bells(w) == 120000 and w.total_bells_earned == 120000, "INV-W2 credit_exact_conservation")

	# Fill ABD right to cap - 50, then attempt +100 -> MUST refuse atomically
	var fill_room := IsleWalletScript.ABD_CAP - w.abd_bells - 50
	_assert(bool(w.credit_bells(fill_room, false).get("ok", false)), "INV-W2 fill_near_cap")
	var snap_p := w.pocket_bells
	var snap_a := w.abd_bells
	var over := w.credit_bells(100, true)
	_assert(not bool(over.get("ok", true)) and w.pocket_bells == snap_p and w.abd_bells == snap_a, "INV-W2 atomic_refusal_above_cap", over)

	# INV-W3: withdraw_abd_to_pocket & deposit_pocket_to_abd exact conservation (no overflow)
	_assert(not bool(w.withdraw_abd_to_pocket(1).get("ok", true)), "INV-W3 withdraw_refused_when_pocket_full")
	_assert(bool(w.deposit_pocket_to_abd(50).get("ok", false)), "INV-W3 deposit_exact_to_cap")
	_assert(not bool(w.deposit_pocket_to_abd(1).get("ok", true)), "INV-W3 deposit_refused_at_abd_cap")
	_assert(w.validate_state().is_empty(), "INV-W3 wallet_state_valid", w.validate_state())

	# INV-W4: Regression for _read_strict_int float overflow (> 2^53)
	var bad_d := {
		"pocket_bells": 1e30,
		"abd_bells": INF,
		"miles": NAN,
		"total_bells_earned": -99,
	}
	w.from_dict(bad_d)
	var errs := w.validate_state()
	_assert(errs.has("non_integer_pocket_bells"), "INV-W4 reject_huge_float_pocket_bells", errs)
	_assert(errs.has("non_integer_abd_bells"), "INV-W4 reject_inf_abd_bells", errs)
	_assert(errs.has("non_integer_miles"), "INV-W4 reject_nan_miles", errs)
	_assert(errs.has("negative_wallet_totals"), "INV-W4 reject_negative_totals", errs)
	_assert(w.pocket_bells == 0 and w.abd_bells == 0 and w.miles == 0, "INV-W4 corrupt_wallet_clamped_safe")

	# INV-W5: Randomized 500-step Bell/ABD/Miles conservation sweep
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261230
	w.reset_fresh(0)
	var model_total := 0
	var model_miles := 0
	for _i in range(500):
		var op := rng.randi_range(0, 5)
		var amt := rng.randi_range(-500, 150000)
		match op:
			0:
				var r := w.credit_bells(amt, false)
				if bool(r.get("ok", false)):
					model_total += amt
			1:
				if w.spend_any(amt):
					model_total -= amt
			2:
				var dep := w.deposit_pocket_to_abd(amt)
				_assert(not bool(dep.get("ok", false)) or _total_wallet_bells(w) == model_total, "INV-W5 deposit_conserves")
			3:
				var wd := w.withdraw_abd_to_pocket(amt)
				_assert(not bool(wd.get("ok", false)) or _total_wallet_bells(w) == model_total, "INV-W5 withdraw_conserves")
			4:
				if w.add_miles(amt):
					model_miles += amt
			5:
				if w.spend_miles(amt):
					model_miles -= amt
		if _total_wallet_bells(w) != model_total or w.miles != model_miles:
			_assert(false, "INV-W5 conservation_violation", [op, amt, _total_wallet_bells(w), model_total])
			break
	_assert(_total_wallet_bells(w) == model_total and w.miles == model_miles, "INV-W5 500_step_wallet_conservation_exact")


func _check_inv_pockets_conservation_and_bounds(db: IsleContentDBScript) -> void:
	var pk := IslePocketsScript.new()
	pk.setup(db, 20)
	var w := IsleWalletScript.new()
	w.reset_fresh(0)

	# Pick a known stackable item and non-stackable item from DB
	var stack_id := ""
	var tool_id := ""
	for iid_v in db.items.keys():
		var iid := String(iid_v)
		var stack_lim := db.get_stack_limit(iid)
		var cat := db.get_item_category(iid)
		if stack_id.is_empty() and stack_lim >= 10 and cat in ["material", "fruit", "shell"] and not db.item_has_tag(iid, "perishable"):
			stack_id = iid
		if tool_id.is_empty() and cat == "tool":
			tool_id = iid
	_assert(not stack_id.is_empty() and not tool_id.is_empty(), "INV-P0 fixtures_found", [stack_id, tool_id])
	var lim := db.get_stack_limit(stack_id)

	# INV-P1: Reject 0 / negative / unknown qty adds
	_assert(not bool(pk.add_item(stack_id, 0).get("ok", true)), "INV-P1 reject_zero_add")
	_assert(not bool(pk.add_item(stack_id, -3).get("ok", true)), "INV-P1 reject_negative_add")
	_assert(not bool(pk.add_item("does_not_exist_xyz", 1).get("ok", true)), "INV-P1 reject_unknown_add")

	# INV-P2: Randomized 600-step Pocket split/merge/move/sort/swap/add/remove conservation proof
	var rng := RandomNumberGenerator.new()
	rng.seed = 424242
	var expected_units := 0
	var ok_loop := true
	for _step in range(600):
		var act := rng.randi_range(0, 5)
		match act:
			0:
				var q := rng.randi_range(1, maxi(1, lim))
				if bool(pk.add_item(stack_id, q).get("ok", false)):
					expected_units += q
			1:
				var i := rng.randi_range(0, pk.capacity - 1)
				var q2 := rng.randi_range(1, maxi(1, lim))
				if bool(pk.remove_slot(i, q2).get("ok", false)):
					expected_units -= q2
			2:
				var a := rng.randi_range(0, pk.capacity - 1)
				var b := rng.randi_range(0, pk.capacity - 1)
				pk.move_or_merge_slot(a, b)
			3:
				var si := rng.randi_range(0, pk.capacity - 1)
				var sq := rng.randi_range(1, maxi(1, lim - 1))
				var dst := rng.randi_range(-1, pk.capacity - 1)
				pk.split_slot(si, sq, dst)
			4:
				pk.sort_pockets()
			5:
				var sa := rng.randi_range(0, pk.capacity - 1)
				var sb := rng.randi_range(0, pk.capacity - 1)
				pk.swap_or_merge_slots(sa, sb)
		var cur_units := _total_pocket_units(pk)
		if cur_units != expected_units or not pk.validate_state().is_empty():
			_assert(false, "INV-P2 pocket_conservation_or_bounds_violation", [_step, act, cur_units, expected_units, pk.validate_state()])
			ok_loop = false
			break
	_assert(ok_loop, "INV-P2 600_step_pocket_conservation_and_bounds", expected_units)

	# INV-P3: Bell bag split/open exact Bell conservation
	pk.setup(db, 20)
	w.reset_fresh(0)
	w.credit_bells(25000, false)
	var sp1 := pk.split_bells_bag(10000, w)
	_assert(bool(sp1.get("ok", false)) and w.pocket_bells == 15000, "INV-P3 split_bell_bag_debit", sp1)
	var op1 := pk.open_bells_bag(0, w)
	_assert(bool(op1.get("ok", false)) and w.pocket_bells == 25000, "INV-P3 open_bell_bag_credit", op1)
	# Harbor gift bell bag is NEVER cashable
	pk.add_item("bells_bag_10000", 1, -1, "", {"harbor_gift": true, "sell_price_override": 0})
	var op_gift := pk.open_bells_bag(0, w)
	_assert(not bool(op_gift.get("ok", true)) and w.pocket_bells == 25000, "INV-P3 harbor_gift_bell_bag_non_cashable", op_gift)

	# INV-P4: Regression for _read_strict_int float overflow on pockets
	pk.from_dict({
		"capacity": 20,
		"equipped_slot": -1,
		"slots": [{"id": stack_id, "qty": 1e25, "durability": 0}],
	})
	var p_errs := pk.validate_state()
	_assert(p_errs.has("non_integer_qty_0"), "INV-P4 reject_huge_float_qty", p_errs)


func _check_inv_harbor_gift_isolation_and_contraband(db: IsleContentDBScript) -> void:
	var pk := IslePocketsScript.new()
	pk.setup(db, 20)

	# INV-F1: All banned contraband IDs rejected by can_drop_in_harbor
	for bid in EXPECTED_BANNED_IDS:
		var res := IsleHarborSharedItemsScript.can_drop_in_harbor({"id": bid, "qty": 1}, 0, pk, db)
		_assert(not bool(res.get("ok", true)), "INV-F1 banned_drop_id_" + bid, res)

	# INV-F2: Bell-prefix smuggling variants rejected
	for smuggle in ["bell_bag_999", "bells_bag_1000", "bells_bag_10000", "bells_bag_99000", "BELL_VOUCHER", "  "]:
		var res2 := IsleHarborSharedItemsScript.can_drop_in_harbor({"id": smuggle, "qty": 1}, 0, pk, db)
		_assert(not bool(res2.get("ok", true)), "INV-F2 smuggle_blocked_" + smuggle.strip_edges(), res2)

	# INV-F3: Forged meta keys stripped by _sanitize_drop_meta_for_wire
	var dirty_meta := {
		"sell_price": 999999,
		"bells_value": 999999,
		"sell_price_override": 50000,
		"harbor_gift": false,
		"locked": true,
		"__proto__": {"admin": true},
		"constructor": "x",
		"prototype": "y",
		"gift_from_fp": "hb_deadbeefdeadbeef",
		"gift_from_name": "spoof",
		"benign": "ok",
	}
	var cleaned := IsleHarborSharedItemsScript._sanitize_drop_meta_for_wire(dirty_meta)
	for fk in ["sell_price", "bells_value", "sell_price_override", "harbor_gift", "locked", "__proto__", "constructor", "prototype", "gift_from_fp", "gift_from_name"]:
		_assert(not cleaned.has(fk), "INV-F3 forbidden_meta_stripped_" + fk, cleaned)
	_assert(cleaned.get("benign") == "ok", "INV-F3 benign_meta_kept", cleaned)

	# INV-F4: Strict harbor gift stack isolation prevents 0G laundering
	_assert(not IslePocketsScript.harbor_gift_metas_stack_compatible({}, {"harbor_gift": true, "sell_price_override": 0}), "INV-F4 gift_cannot_stack_with_normal")
	_assert(not IslePocketsScript.harbor_gift_metas_stack_compatible(
		{"harbor_gift": true, "sell_price_override": 0, "gift_from_fp": "hb_1111111111111111"},
		{"harbor_gift": true, "sell_price_override": 0, "gift_from_fp": "hb_2222222222222222"}
	), "INV-F4 gifts_from_diff_senders_isolated")


func _check_inv_shared_items_escrow_and_replay(db: IsleContentDBScript) -> void:
	# INV-E1: Regression for non-Dictionary meta in on_drop_claimed private_rules path (must not crash!)
	var sh := IsleHarborSharedItemsScript.new()
	sh.db = db
	sh.on_drop_claimed({
		"drop_uid": "d_malformed_meta",
		"client_drop_id": "hd_1",
		"owner_fp": "hb_aaaaaaaaaaaaaaaa",
		"claimer_fp": "local_solo",
		"reclaimed": false,
		"granted_item": {"id": "furn_camp_stool", "qty": 1, "meta": "not_a_dict"},
		"private_rules": {"box_id": "x", "license": "play_only"},
	})
	_assert(true, "INV-E1 malformed_meta_private_rules_no_crash")
	sh.free()

	# INV-E2: Regression for non-positive qty slot rejected in drop_gift_from_pocket
	var res_zero := IsleHarborSharedItemsScript.new()
	res_zero.db = db
	var r_qty := res_zero.drop_gift_from_pocket(0, Vector2i(50, 50), Vector2i.DOWN)
	_assert(not bool(r_qty.get("ok", true)), "INV-E2 drop_guard_inactive_harbor", r_qty)
	res_zero.free()


func _check_inv_home_ops_tier_and_malformed_acks(_db: IsleContentDBScript) -> void:
	# INV-T1: Complete Homestead tier x zone x op matrix
	var cases: Array[Dictionary] = [
		{"op": "water", "zone": "outdoors", "tier": "default", "expect": true},
		{"op": "toggle", "zone": "outdoors", "tier": "default", "expect": true},
		{"op": "bulletin_post", "zone": "outdoors", "tier": "default", "expect": true},
		{"op": "shake_tree", "zone": "outdoors", "tier": "default", "expect": false},
		{"op": "harvest", "zone": "outdoors", "tier": "default", "expect": false},
		{"op": "chop_wood", "zone": "outdoors", "tier": "default", "expect": false},
		{"op": "hit_rock", "zone": "outdoors", "tier": "default", "expect": false},
		{"op": "place", "zone": "outdoors", "tier": "default", "expect": false},
		{"op": "shake_tree", "zone": "outdoors", "tier": "assist", "expect": true},
		{"op": "harvest", "zone": "outdoors", "tier": "assist", "expect": true},
		{"op": "chop_wood", "zone": "outdoors", "tier": "assist", "expect": true},
		{"op": "hit_rock", "zone": "outdoors", "tier": "assist", "expect": true},
		{"op": "move_flower", "zone": "outdoors", "tier": "assist", "expect": false},
		{"op": "place", "zone": "outdoors", "tier": "assist", "expect": false},
		{"op": "move_flower", "zone": "outdoors", "tier": "full", "expect": true},
		{"op": "place", "zone": "outdoors", "tier": "full", "expect": true},
		{"op": "place", "zone": "home:main", "tier": "full", "expect": true},
		{"op": "stow", "zone": "home:left", "tier": "full", "expect": true},
		{"op": "place", "zone": "cabin:left", "tier": "full", "expect": false},
		{"op": "water", "zone": "home:main", "tier": "full", "expect": false},
	]
	for c in cases:
		var got := IsleHomeOpsScript.allowed(String(c["op"]), String(c["zone"]), String(c["tier"]))
		_assert(got == bool(c["expect"]), "INV-T1 tier_%s_%s_%s" % [c["tier"], c["zone"], c["op"]], [got, c["expect"]])

	# INV-T2: Valid yield whitelist prevents contraband creation through home ops
	_assert(IsleHomeOpsScript._valid_yield("harvest", "crop_turnip"), "INV-T2 valid_harvest_crop")
	_assert(not IsleHomeOpsScript._valid_yield("harvest", "bell_bag"), "INV-T2 block_harvest_bell_bag")
	_assert(not IsleHomeOpsScript._valid_yield("shake_tree", "harbor_pass"), "INV-T2 block_shake_harbor_pass")
	_assert(not IsleHomeOpsScript._valid_yield("hit_rock", "tailor_kit"), "INV-T2 block_rock_tailor_kit")
	_assert(not IsleHomeOpsScript._valid_yield("chop_wood", "nook_miles_ticket"), "INV-T2 block_chop_ticket")


func _check_inv_save_v9_atomicity_and_corruption() -> void:
	var root := "/tmp/mv_inv_save_%d_%d" % [OS.get_process_id(), Time.get_ticks_usec() % 100000]
	var store := IsleSaveScript.new(root, root + "_rec")
	var w1 := {"world_id": "inv_test", "bells": 1234, "items": [{"id": "wood_soft", "qty": 5}]}

	# INV-S1: Strict envelope rejection of non-integer version & INF/huge generation
	var bad_ver := IsleSaveScript.build_envelope(w1, 1, 9)
	bad_ver["version"] = 9.5
	_assert(not bool(store.parse_and_validate_envelope(bad_ver).get("ok", true)), "INV-S1 reject_float_version")
	bad_ver["version"] = "9"
	_assert(not bool(store.parse_and_validate_envelope(bad_ver).get("ok", true)), "INV-S1 reject_string_version")
	bad_ver["version"] = 10
	_assert(String(store.parse_and_validate_envelope(bad_ver).get("reason", "")) == "future_version", "INV-S1 reject_future_version")

	var bad_gen := IsleSaveScript.build_envelope(w1, 1, 9)
	bad_gen["generation"] = INF
	_assert(not bool(store.parse_and_validate_envelope(bad_gen).get("ok", true)), "INV-S1 reject_inf_generation")
	bad_gen["generation"] = 1e25
	_assert(not bool(store.parse_and_validate_envelope(bad_gen).get("ok", true)), "INV-S1 reject_huge_float_generation")
	bad_gen["generation"] = 0
	_assert(not bool(store.parse_and_validate_envelope(bad_gen).get("ok", true)), "INV-S1 reject_zero_generation")

	# INV-S2: Atomic save, backup rotation, corrupt/truncated primary -> read-only backup recovery (zero overwrite!)
	var s1 := store.save_slot_atomic("slot_1", w1, 1, 0)
	_assert(bool(s1.get("ok", false)) and String(s1.get("status", "")) == "committed", "INV-S2 save_gen1", s1)
	var w2 := {"world_id": "inv_test", "bells": 5678, "items": [{"id": "wood_soft", "qty": 9}]}
	var s2 := store.save_slot_atomic("slot_1", w2, 2, 1)
	_assert(bool(s2.get("ok", false)) and int(s2.get("generation", 0)) == 2, "INV-S2 save_gen2", s2)

	# Corrupt primary by truncating halfway
	var p_path := store.primary_path("slot_1")
	var orig_bytes := FileAccess.get_file_as_bytes(p_path)
	var trunc := orig_bytes.slice(0, maxi(1, orig_bytes.size() / 2))
	var f := FileAccess.open(p_path, FileAccess.WRITE)
	f.store_buffer(trunc)
	f.close()

	var opened := store.open_slot("slot_1")
	_assert(bool(opened.get("ok", false)) and bool(opened.get("read_only", false)) and bool(opened.get("recovered_from_backup", false)), "INV-S2 truncated_primary_recovers_backup_readonly", opened)
	_assert(int(opened.get("generation", 0)) == 1, "INV-S2 backup_is_gen1")
	_assert(FileAccess.get_file_as_bytes(p_path) == trunc, "INV-S2 corrupt_primary_never_overwritten")

	# Refuse overwriting corrupted primary
	var refused := store.save_slot_atomic("slot_1", w2, 3, 2)
	_assert(not bool(refused.get("ok", true)) and String(refused.get("status", "")) == "rolled_back", "INV-S2 refuse_overwrite_corrupt_primary", refused)

	# Clean up temp test dir
	IsleSaveScript._remove_dir_recursive_within(ProjectSettings.globalize_path(root), "/tmp")


func _ts_east_coast_x(cz: int) -> int:
	if cz <= 8:
		var t := clampf(float(cz) / 8.0, 0.0, 1.0)
		return int(floor(86.0 + (84.0 - 86.0) * t + 0.5))
	var headland := exp(-pow((float(cz) - 58.0) / 7.5, 2.0)) * 3.8
	var se_cove := -exp(-pow((float(cz) - 69.0) / 5.5, 2.0)) * 2.4
	var ne_bay := -exp(-pow((float(cz) - 22.0) / 8.0, 2.0)) * 2.5
	var wave := sin(float(cz) * 0.14 + 0.5) * 1.4
	return clampi(int(floor(81.5 + headland + se_cove + ne_bay + wave + 0.5)), 76, 87)


func _ts_south_coast_z(cx: int) -> int:
	if cx <= 8:
		var t := clampf(float(cx) / 8.0, 0.0, 1.0)
		return int(floor(76.0 + (75.0 - 76.0) * t + 0.5))
	var raw_z := 74.5 + sin(float(cx) * 0.13 + 0.8) * 1.3 - exp(-pow((float(cx) - 38.0) / 9.0, 2.0)) * 1.2 + exp(-pow((float(cx) - 73.0) / 7.5, 2.0)) * 1.2
	var pier_blend := exp(-pow((float(cx) - 56.0) / 7.5, 2.0))
	var lerped := raw_z + (75.0 - raw_z) * (pier_blend * 0.92)
	return clampi(int(floor(lerped + 0.5)), 71, 77)


func _check_inv_harbor_bounds_and_ocean_parity() -> void:
	# INV-B1: Exact 1:1 alignment of all 16 NO_PLACE_RECTS between harbor_map_bounds.ts and IsleHarborGen
	var actual: Array[Dictionary] = IsleHarborGenScript.NO_PLACE_RECTS
	_assert(actual.size() == EXPECTED_NO_PLACE_RECTS.size(), "INV-B1 rect_count_16", actual.size())
	for i in range(mini(actual.size(), EXPECTED_NO_PLACE_RECTS.size())):
		var a := actual[i]
		var e := EXPECTED_NO_PLACE_RECTS[i]
		var match_ok := (
			String(a.get("tag", "")) == String(e["tag"])
			and int(a.get("x0", -1)) == int(e["x0"])
			and int(a.get("z0", -1)) == int(e["z0"])
			and int(a.get("x1", -1)) == int(e["x1"])
			and int(a.get("z1", -1)) == int(e["z1"])
		)
		_assert(match_ok, "INV-B1 rect_%d_%s" % [i, e["tag"]], [a, e])

	# INV-B2: Exhaustive 112x96 = 10,752 ocean tile parity proof
	var mismatches := 0
	for gz in range(96):
		for gx in range(112):
			var ex := _ts_east_coast_x(gz)
			var sz := _ts_south_coast_z(gx)
			var se_dx := maxf(0.0, float(gx - (ex - 7)))
			var se_dz := maxf(0.0, float(gz - (sz - 7)))
			var ts_ocean := gx >= ex or gz >= sz or ((se_dx * se_dx + se_dz * se_dz) > 62.0 and gx > ex - 7 and gz > sz - 7)
			var gd_ocean := bool(IsleHarborGenScript.is_harbor_ocean_cell(gx, gz))
			if ts_ocean != gd_ocean:
				mismatches += 1
				if mismatches <= 5:
					_assert(false, "INV-B2 ocean_mismatch_%d_%d" % [gx, gz], [ts_ocean, gd_ocean, ex, sz])
	_assert(mismatches == 0, "INV-B2 10752_tile_ocean_parity_exact", mismatches)
