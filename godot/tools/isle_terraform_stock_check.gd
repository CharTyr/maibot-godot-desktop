extends SceneTree
## Run with -- --benchmark for the paired 1,800-update toolbar comparison.
const Kernel = preload("res://scripts/isle/core/isle_kernel.gd")
const Bar = preload("res://scripts/isle/ui/isle_terraforming_bar.gd")
const Strokes = preload("res://scripts/isle/activities/isle_terraform_strokes.gd")
const Ledger = Strokes.Ledger
const Map = Strokes.Map
const N := 1800

var failures := 0
var db := IsleContentDB.new()
var bag := IslePockets.new()
var home := IsleHome.new()
var bar := Bar.new()


func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		push_error(label)


func _init() -> void:
	_run.call_deferred()


func _run() -> void:
	if not db.load_all():
		quit(1)
		return
	bag.setup(db)
	bar.is_active = true
	if "--benchmark" in OS.get_cmdline_user_args():
		_benchmark()
	_inventory_changes()
	_switch_slots()
	bar.free()
	_kernel_tick()
	print("ISLE_TERRAFORM_STOCK failures=", failures)
	quit(1 if failures else 0)


func _fill(count: int) -> void:
	home.stage = 1
	home.independent_storage_capacity = 5000
	var entries := home.edit_storage()
	entries.clear()
	for i in count:
		var id := "stone" if i % 10 == 0 else ("clay" if i % 10 == 1 else "furn_hay_bed")
		entries.append({"id": id, "qty": db.get_stack_limit(id), "variant": "", "meta": {}, "durability": 0})
	check(home.validate_state().is_empty(), "invalid storage fixture")


# Keep the original two-scan implementation for the paired comparison.
class Original extends Ledger:
	func available(id: String) -> int:
		var total := 0
		for i in pockets.slots.size():
			var entry := pockets.peek_slot(i)
			if i != pockets.equipped_slot and _usable(entry, id):
				total += int(entry.qty)
		for entry in home.storage_items:
			if _usable(entry, id):
				total += int(entry.qty)
		return total


func _reference(op: String, ground: int, path: int) -> String:
	var costs := Strokes.cost(op, ground, path)
	var labels := PackedStringArray()
	var ledger := Original.new(bag, home)
	for id: String in costs:
		labels.append("%s ×%d / %d" % [db.get_item_name(id), costs[id], ledger.available(id)])
	return "口袋+仓  " + "   ".join(labels) if not labels.is_empty() else ""


func _sample(period: int, cached: bool) -> Dictionary:
	home.edit_storage()[0].meta = {}
	bag.setup(db)
	var scans := bar.storage_scans
	var rows := PackedStringArray()
	var start := Time.get_ticks_usec()
	for i in N:
		if period and i and i % period == 0:
			home.edit_storage()[0].meta = {"locked": (i / period) % 2 == 1}
		if cached:
			bar.sync_stock(bag, home, "cliff_up", 0, 0)
			rows.append(bar._stock)
		else:
			rows.append(_reference("cliff_up", 0, 0))
	var elapsed := Time.get_ticks_usec() - start
	return {"us": elapsed, "rows": rows, "scans": bar.storage_scans - scans}


func _benchmark() -> void:
	for slots in [80, 5000]:
		_fill(slots)
		for period in [0, 60]:
			for rep in 3:
				var a := _sample(period, rep == 1)
				var b := _sample(period, rep != 1)
				var old := b if rep == 1 else a
				var current := a if rep == 1 else b
				check(old.rows == current.rows, "benchmark label mismatch")
				check(current.scans == (1 if period == 0 else N / period), "unexpected storage scans")
				print("STOCK slots=%d period=%d reference_us=%d toolbar_us=%d scans=%d speedup=%.1f" % [
					slots, period, old.us, current.us, current.scans, float(old.us) / current.us])


func _refresh(label: String, op := "cliff_up", ground := 0, path := 0) -> void:
	bar.sync_stock(bag, home, op, ground, path)
	check(bar._stock == _reference(op, ground, path), label + " " + bar._stock)


func _inventory_changes() -> void:
	_fill(0)
	bag.setup(db)
	var ledger := Ledger.new(bag, home)
	_refresh("empty")
	check(bag.add_item("stone", 5).ok and bag.add_item("clay", 3).ok, "add")
	_refresh("added")
	var scans := bar.storage_scans
	for i in 60:
		bag.edit_slots()[0].meta.locked = i % 2 == 0
		_refresh("lock %d" % i)
	bag.equipped_slot = 0
	_refresh("equipped")
	bag.unequip()
	_refresh("unequipped")
	check(bar.storage_scans == scans, "pocket-only edits scanned storage")
	check(home.deposit_from_pocket(0, bag, db).ok, "deposit")
	_refresh("deposit")
	check(home.withdraw_to_pocket(0, 2, bag, db).ok, "withdraw")
	_refresh("withdraw")
	home.edit_storage()[0].locked = true
	_refresh("locked storage")
	home.edit_storage()[0].locked = false
	for flag in ["protected", "keepsake", "harbor_gift", "sell_price_override"]:
		var meta := {flag: 0 if flag == "sell_price_override" else true}
		bag.edit_slots()[0].meta = meta
		home.edit_storage()[0].meta = meta
		_refresh(flag)
		check(ledger.available("stone") == 0, flag + " must block payment")
	bag.edit_slots()[0].meta = {}
	home.edit_storage()[0].meta = {}
	_refresh("restored")
	var before := [bag.to_dict(), home.to_dict()]
	var paid := ledger.consume_build_materials({"stone": 4, "clay": 1})
	check(paid.ok and not paid.receipt[0].storage and paid.receipt[1].storage, "pocket priority")
	_refresh("debit")
	check(ledger.consume_build_materials({"stone": -4, "clay": -1}, paid.receipt).ok, "refund")
	_refresh("refunded")
	check([bag.to_dict(), home.to_dict()] == before, "refund must restore source stacks")
	check(IsleShop.new().sell_slots([0], bag, IsleWallet.new(), db, "").ok, "trade")
	_refresh("sold")
	home.renovation.active_project = {"status": "preparing", "required_materials": {"stone": 1}}
	check(home.renovation.deposit_materials("clover", "stone", 1, bag, home, db).ok, "donate from storage")
	_refresh("donated")
	var diy := IsleDiy.new()
	diy.setup(db)
	check(diy._consume_linked({"stone": 1, "clay": 1}, bag, {}, home).ok, "linked workbench")
	_refresh("crafted")
	bag.from_dict(before[0])
	home.from_dict(before[1], db)
	_refresh("reloaded")
	_refresh("sea", "reclaim_grass", Map.Ground.SEA)
	_refresh("land", "reclaim_grass", Map.Ground.GRASS)
	_refresh("road", "path", 0, Map.PathKind.STONE)
	_refresh("free", "path")
	_fill(5000)
	for i in bag.count_free_slots():
		check(bag.add_item("furn_hay_bed").ok, "fill pockets")
	_refresh("full")
	before = [bag.to_dict(), home.to_dict()]
	var denied := ledger.consume_build_materials({"stone": 1, "wood_soft": -1})
	check(not denied.ok and denied.reason == "storage_full", "partial debit should fail")
	_refresh("refund failed")
	check(before == [bag.to_dict(), home.to_dict()], "partial debit was not rolled back")


func _switch_slots() -> void:
	var k := Kernel.new()
	var store := IsleSave.new("user://stock_slots_%d_%d" % [OS.get_process_id(), Time.get_ticks_usec()])
	for index in 3:
		var slot := "slot_2" if index == 1 else "slot_1"
		bag = IslePockets.new()
		bag.setup(db)
		home = IsleHome.new()
		var session := IsleSession.new(store)
		session.register_module("pockets", k._wrap_module(bag))
		session.register_module("home", k._wrap_module(home))
		var opened := session.open_or_create(slot)
		check(opened.ok and opened.is_new == (index < 2), "open " + slot)
		var qty := 3 if slot == "slot_1" else 7
		if opened.is_new:
			var result := session.commit_op("clover", "add_stock", func() -> Dictionary:
				home.stage = 1
				home._append_or_merge_storage("clay", qty, 0, "", {}, db)
				return bag.add_item("stone", qty)
			)
			check(result.ok, "write " + slot + " " + str(result))
		check(bag.count_item("stone") == qty and home.storage_items[0].qty == qty, "read " + slot)
		_refresh("switched to " + slot)
	k.free()


func _kernel_tick() -> void:
	var k := Kernel.new()
	root.add_child(k)
	var args := PackedStringArray(["--isle-slot=slot_1", "--isle-seed=973", "--isle-skip-onboarding", "--no-resident-gateway"])
	var path := "user://stock_%d_%d" % [OS.get_process_id(), Time.get_ticks_usec()]
	var boot := k.boot(null, args, path)
	if not boot.ok:
		check(false, "boot " + str(boot))
		k.free()
		return
	k.set_process(false)
	k.island_eval.island_designer_unlocked = true
	k.onboarding.unlock_app("designer")
	for permit in Strokes.TF.VALID_PERMIT_IDS:
		k.terraforming.unlock_permit(permit)
	check(k.toggle_terraforming_helmet_op(1).ok, "enable construction")
	k.terraforming.set_active_mode("cliff")
	k.terraforming.cliff_raise = true
	bag = k.pockets
	home = k.home
	db = k.db
	bag.setup(db)
	_fill(5000)
	var pc := k.get_player_cell()
	var toolbar: Bar = k.ui_root.terraforming_bar
	var timings := PackedInt64Array()
	timings.resize(N)
	for i in N:
		var start := Time.get_ticks_usec()
		k._tick_m7_outdoor_runtime(pc, false)
		timings[i] = Time.get_ticks_usec() - start
	var first := timings[0]
	timings.sort()
	print("KERNEL updates=%d first_us=%d p95_us=%d max_us=%d pocket_scans=%d storage_scans=%d" % [
		N, first, timings[ceili(N * 0.95) - 1], timings[-1], toolbar.pocket_scans, toolbar.storage_scans])
	check(toolbar.pocket_scans == 1 and toolbar.storage_scans == 1, "static kernel scans")
	check(toolbar._stock == _reference("cliff_up", 0, 0), "kernel stock")
	k._tick_m7_outdoor_runtime(pc, true)
	home.edit_storage()[0].meta.locked = true
	k._tick_m7_outdoor_runtime(pc, false)
	check(toolbar.pocket_scans == 2 and toolbar.storage_scans == 2 and toolbar._stock == _reference("cliff_up", 0, 0), "reopen")
	_fill(2)
	k._tick_m7_outdoor_runtime(pc, false)
	var before := toolbar._stock
	var rejected := k.session.commit_op("starter_uchi", "test_rollback", func() -> Dictionary:
		bag.add_item("stone", 2)
		home.edit_storage()[1].meta.locked = true
		k._tick_m7_outdoor_runtime(pc, false)
		check(toolbar._stock != before and toolbar._stock == _reference("cliff_up", 0, 0), "pending debit")
		return {"ok": false, "reason": "test_failure"}
	, "", {}, true, PackedStringArray(["residents", "homes"]))
	k._tick_m7_outdoor_runtime(pc, false)
	check(rejected.status == "rolled_back" and toolbar._stock == before, "transaction rollback")

	var cell := Vector2i(9, 9)
	for z in range(8, 11):
		for x in range(8, 11):
			k.tile_map.set_ground(x, z, Map.Ground.GRASS)
			k.tile_map.set_height(x, z, 1)
	k._terraform_hover_cell = cell
	var edit := k.terraform_apply_op(cell)
	check(edit.ok, "apply " + str(edit))
	k._tick_m7_outdoor_runtime(pc, false)
	var after := toolbar._stock
	check(after != before and after == _reference("cliff_up", 0, 0), "apply stock")
	k._build_command("undo")
	k._tick_m7_outdoor_runtime(pc, false)
	check(toolbar._stock == before and toolbar._stock == _reference("cliff_up", 0, 0), "undo stock")
	k._build_command("redo")
	k._tick_m7_outdoor_runtime(pc, false)
	check(toolbar._stock == after and toolbar._stock == _reference("cliff_up", 0, 0), "redo stock")
	k.shutdown_kernel()
	k.free()
