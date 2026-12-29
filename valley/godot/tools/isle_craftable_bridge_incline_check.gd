extends SceneTree
## Exercise the production transactions, including v8 disk reload, without touching player slots.

const Infra = preload("res://scripts/isle/facilities/isle_infrastructure.gd")
const History = preload("res://scripts/isle/activities/isle_outdoor_history.gd")
const Map = preload("res://scripts/isle/world/isle_tile_map.gd")
const G = Map.Ground
const Kernel = preload("res://scripts/isle/core/isle_kernel.gd")
const BP = preload("res://scripts/isle/facilities/isle_house_blueprint.gd")
const Gen = preload("res://scripts/isle/world/isle_island_gen.gd")
const BOOK := "bridge_incline_recipe_book"
var passed := 0
var failed := 0
var save_root := "user://infra_test_%d_%d" % [OS.get_process_id(), Time.get_ticks_usec()]
var k: Kernel


func _initialize() -> void:
	call_deferred("_run")


func check(ok: bool, label: String) -> void:
	if ok:
		passed += 1
	else:
		failed += 1
		push_error("[FAIL] " + label)


func boot() -> void:
	k = Kernel.new()
	root.add_child(k)
	var res := k.boot(null, PackedStringArray(["--isle-slot=infra", "--isle-seed=20260404", "--isle-sim-utc=1781494200", "--isle-skip-onboarding", "--no-resident-gateway"]), save_root)
	check(res.ok, "isolated boot " + str(res))


func close_kernel() -> void:
	k.shutdown_kernel()
	root.remove_child(k)
	k.free()


func _run() -> void:
	boot()
	test_legacy()
	test_craft()
	test_sites()
	test_house()
	close_kernel()
	print("[SUMMARY] isle_craftable_bridge_incline_check passed=%d failed=%d" % [passed, failed])
	quit(0 if failed == 0 and passed >= 90 else 1)


func test_legacy() -> void:
	var m := k.tile_map
	var site := k.construction.auto_find_bridge_site(m)
	var ramp := k.construction.auto_find_incline_site(m)
	check(site.ok and ramp.ok, "legacy fixture sites")
	m.add_bridge("legacy", site.cx, site.cz, site.dir, site.span, "stone_bridge")
	var side := Vector2i.RIGHT if ramp.dir in ["north", "south"] else Vector2i.DOWN
	for i in 2:
		m.set_ramp(ramp.cx + side.x * i, ramp.cz + side.y * i, ramp.dir, "brick_staircase")
	var c := Vector2i(site.cx, site.cz) - (Vector2i.RIGHT if site.dir == "east" else Vector2i.DOWN)
	check(m.add_placement({"id": "old_post", "kind": "construction_site", "cx": c.x, "cz": c.y, "blocking": true}), "legacy post")
	k.construction.active_project = {"kind": "bridge", "cost": 50000, "donated": 4321, "site_pids": ["old_post"]}
	k.wallet.abd_bells = k.wallet.ABD_CAP - 4000
	var cash := k.wallet.pocket_bells
	check(k.manual_save_now().ok, "write legacy v8")
	close_kernel()
	boot()
	m = k.tile_map
	check(m.placements.get("legacy", {}).get("item_id") == "furn_bridge_stone", "restored bridge")
	check(m.get_ground_placement_at(ramp.cx, ramp.cz).get("item_id") == "furn_incline_brick", "paired ramp")
	check(k.construction.active_project.is_empty() and not m.placements.has("old_post"), "removed old post")
	check(k.wallet.abd_bells == k.wallet.ABD_CAP and k.wallet.pocket_bells == cash + 321, "exact split refund")
	var count := m.placements.size()
	check(k.construction.migrate_legacy(k).ok and m.placements.size() == count and k.wallet.pocket_bells == cash + 321, "idempotent migration")
	var lake := Map.new()
	Gen.generate_island(lake, 20260404, 0, "north", "Lake", true)
	check(lake.bridges.has("bridge_starter_01"), "lake starter bridge")
	for b in lake.bridges.values():
		var step := Vector2i.RIGHT if b.dir == "east" else Vector2i.DOWN
		for i in range(-1, b.span + 1):
			check(lake.is_water_cell(b.cx + i * step.x, b.cz + i * step.y) == (i >= 0 and i < b.span), "starter excludes banks")
		lake.add_bridge(b.id, b.cx - step.x, b.cz - step.y, b.dir, b.span + 2, b.style)
		check(Infra.backfill(lake, k.db).ok and lake.bridges[b.id].span == b.span and lake.bridges[b.id].cx == b.cx and lake.bridges[b.id].cz == b.cz, "old starter corrected")


func test_craft() -> void:
	var p := k.pockets
	var h := k.home
	p.reset_fresh()
	h.storage_items.clear()
	k.wallet.miles = 1800
	check(not k.diy.is_learned("diy_bridge_stone"), "advanced locked")
	var buy := k.nook_stop.redeem_miles_offer(BOOK, k.wallet, p, k.diy, k.nook_miles, null, null, k.db)
	check(buy.ok and k.wallet.miles == 0, "book 1800 " + str(buy))
	check(not k.nook_stop.redeem_miles_offer(BOOK, k.wallet, p, k.diy, null, null, null, k.db).ok, "book once")
	var crafted := 0
	for r in k.db.recipes:
		if not k.db.get_item(r.output).has("infra_kind"):
			continue
		check(k.diy.is_learned(r.id), "learned " + r.id)
		for iid in r.ingredients:
			p.add_item(iid)
			h._append_or_merge_storage(iid, int(r.ingredients[iid]) - 1, -1, "", {}, k.db)
		h.storage_items[0].meta.locked = true
		var before := [p.slots.duplicate(true), h.storage_items.duplicate(true)]
		var denied := k.diy.craft_on(r.id, p, "craft", null, 1, {}, {}, h)
		check(not denied.ok and before == [p.slots, h.storage_items], "locked atomic " + r.id)
		h.storage_items[0].meta.clear()
		var res := k.diy.craft_on(r.id, p, "craft", null, 1, {}, {}, h)
		check(res.ok and p.count_item(r.output) == 1 and h.storage_items.is_empty(), "joint craft " + r.id)
		crafted += 1
	check(crafted == 9, "five bridges four inclines")
	while p.count_free_slots() > 0:
		p.add_item("furn_bridge_log")
	for iid in k.db.get_recipe("diy_bridge_log").ingredients:
		h._append_or_merge_storage(iid, k.db.get_recipe("diy_bridge_log").ingredients[iid], -1, "", {}, k.db)
	check(k.diy.craft_on("diy_bridge_log", p, "craft", null, 1, {}, {}, h).ok and h.storage_items[0].id == "furn_bridge_log", "full pocket to storage")
	p.reset_fresh()


func flat() -> Map:
	var m := Map.new()
	m.ground_arr.fill(G.GRASS)
	m.height_arr.fill(1)
	m.landmarks = {"airport_tile": [55, 84], "plaza_origin": [54, 51]}
	return m


func test_sites() -> void:
	var p := k.pockets
	for water in [G.RIVER, G.POND, G.SEA]:
		for span in range(2, 6):
			var m := flat()
			var rot := 90 if span % 2 else 0
			var d := Vector2i.DOWN if rot else Vector2i.RIGHT
			var side := Vector2i.RIGHT if rot else Vector2i.DOWN
			var a := Vector2i(30, 30)
			var b := Vector2i(40, 40)
			for start: Vector2i in [a, b]:
				for i in span:
					for j in 2:
						var c := start + i * d + side * j
						m.set_ground(c.x, c.y, water)
						m.set_height(c.x, c.y, 0 if water == G.SEA else 1)
			p.reset_fresh()
			p.add_item("furn_bridge_log")
			var place := Infra.apply(m, k.db, p, k.home, [], "", a + side + d, rot, 0)
			check(place.ok and place.entry.meta.span == span and m.bridges.has(place.pid), "span %d water %s %s" % [span, water, place])
			if not place.ok:
				continue
			var nav := IsleTileNav.new()
			nav.setup(m)
			check(nav.is_walkable(a.x, a.y) and nav.find_path_cells(a - d, a + d * span).ok, "crossing")
			var sea := IsleSeaField.new()
			sea.rebuild(m, nav)
			check(not sea.is_swimmable(a.x, a.y), "bridge not swimmable")
			check(not Infra.apply(m, k.db, p, k.home, [a], place.pid, b, rot).ok and m.is_bridge_cell(a.x, a.y), "busy move")
			var move := Infra.apply(m, k.db, p, k.home, [], place.pid, b, rot)
			check(move.ok and not m.is_bridge_cell(a.x, a.y) and m.is_bridge_cell(b.x, b.y), "atomic move")
			check(not Infra.apply(m, k.db, p, k.home, [b], place.pid, b, rot, -1, true).ok, "busy stow")
			check(Infra.apply(m, k.db, p, k.home, [], place.pid, b, rot, -1, true).ok and m.bridges.is_empty() and m.placements.is_empty() and p.count_item("furn_bridge_log") == 1, "stow once")
	var slope := flat()
	for z in [30, 31]:
		slope.set_height(31, z, 2)
	p.reset_fresh()
	p.add_item("furn_incline_log")
	var snap := Infra.preview(slope, k.db, "furn_incline_log", Vector2i(30, 30), 0, "", true)
	check(snap.ok and snap.entry.meta.dir == "east", "auto cliff snap")
	var r := Infra.apply(slope, k.db, p, k.home, [], "", Vector2i(30, 30), 90, 0)
	check(r.ok and slope.ramps.size() == 2, "two ramps")
	for x in range(29, 32):
		for z in [30, 31]:
			check(not Infra.apply(slope, k.db, p, k.home, [Vector2i(x, z)], r.pid, Vector2i.ZERO, 0, -1, true).ok, "all six protected")
	check(Infra.apply(slope, k.db, p, k.home, [], r.pid, Vector2i.ZERO, 0, -1, true).ok and slope.ramps.is_empty(), "incline removal")
	p.reset_fresh()
	var slot := p.slots.size() + k.home.storage_items.size()
	k.home.storage_items.append({"id": "furn_incline_log", "qty": 1, "meta": {}})
	var before := History.capture(slope, p, k.home)
	var built := Infra.apply(slope, k.db, p, k.home, [], "", Vector2i(30, 30), 90, slot)
	check(built.ok and slope.ramps.size() == 2, "build directly from storage")
	var record := History.delta(before, History.capture(slope, p, k.home))
	check(not History.replay(record, false, slope, p, k.home, [Vector2i(31, 31)], null).ok and slope.ramps.size() == 2, "busy top blocks undo")
	check(History.replay(record, false, slope, p, k.home, [], null).ok and slope.ramps.is_empty() and k.home.storage_items == before.store, "undo restores storage and removes both ramp cells")
	check(History.replay(record, true, slope, p, k.home, [], null).ok and slope.ramps.size() == 2 and slope.placements.has(built.pid), "redo reinstates ramp and placement")
	slope.landmarks.region = "harbor_bay"
	check(not Infra.preview(slope, k.db, "furn_incline_log", Vector2i(30, 30), 90).ok, "harbor denied")


func test_house() -> void:
	var m := flat()
	m.add_placement({"id": "tent", "kind": "player_tent", "home_id": "home_clover", "cx": 20, "cz": 20, "w": 3, "h": 3, "blocking": true})
	m.add_placement({"id": "wild", "kind": "weed", "cx": 25, "cz": 25, "blocking": false})
	var before := k.wallet.to_dict()
	var site := Vector2i(25, 25)
	var moved := k.home.renovation.relocate_home(k.home, m, k.onboarding, site)
	check(moved.ok and k.onboarding.player_tent_cell == site and m.placements.tent.cx == 25 and not m.placements.has("wild") and before == k.wallet.to_dict(), "free tent move")
	m.add_placement({"id": "protected", "kind": "flower", "cx": 30, "cz": 30, "blocking": false})
	check(not k.home.renovation.relocate_home(k.home, m, k.onboarding, Vector2i(30, 30)).ok and m.placements.has("protected"), "protected garden")
	var bp := BP.default_blueprint_for_stage(7)
	bp.exterior.wing_mode = "rear_t"
	bp.rooms.left.garden_door = true
	bp.rooms.right.garden_door = true
	var plan := BP.build_outdoor_render_plan(bp)
	for role in ["garden_door", "garden_steps"]:
		check(plan.pieces.filter(func(pc): return pc.role == role).size() == 2, role)
	for g in [G.GRASS, G.SEA]:
		m.set_ground(41, 39, g)
		check(BP.check_outdoor_footprint_site(m, 40, 40, 25, 25, 3, 3, 4, 4, true, bp).ok == (g == G.GRASS), "rear wing north clearance")
