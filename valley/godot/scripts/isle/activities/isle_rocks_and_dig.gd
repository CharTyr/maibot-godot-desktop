extends RefCounted
class_name IsleRocksAndDig
## Complete ACNH Ground, Rock, Fossil, Money Tree, Chopping & Traversal Activity Engine:
##   - 6 Island Rocks: 10-second 8-hit timed combo, daily Money Rock exact 16,100 Bells
##     (100, 200, 400, 800, 1000, 2000, 4000, 8000), fruit-stamina rock smash + 1/day respawn
##   - Daily Glowing Spot: dig 1,000 Bells -> bury Bells bag -> Money Tree (<=10k 100% 3x; >10k 30% 3x / 70% 3x10k)
##   - Daily 4 Star-Crack Fossils + Beach Manila Clam water-spurts
##   - Dig/Fill holes, dig up stumps/trees (w/ fruit stamina), 3-hit Wood Chopping (stone axe preserves / iron axe fells)
##   - Vaulting Pole river jump & Ladder cliff climb!

const IsleTileMapScript = preload("res://scripts/isle/world/isle_tile_map.gd")
const IslePocketsScript = preload("res://scripts/isle/player/isle_pockets.gd")
const IsleWalletScript = preload("res://scripts/isle/player/isle_wallet.gd")
const IsleStaminaScript = preload("res://scripts/isle/player/isle_stamina.gd")
const IsleTreesScript = preload("res://scripts/isle/activities/isle_trees.gd")
const IsleToolRingScript = preload("res://scripts/isle/player/isle_tool_ring.gd")
const IsleContentDBScript = preload("res://scripts/isle/core/isle_content_db.gd")
const IsleNookMilesScript = preload("res://scripts/isle/meta/isle_nook_miles.gd")
const IsleRngScript = preload("res://scripts/isle/core/isle_rng.gd")

const TARGET_ROCKS: int = 6
const DAILY_FOSSILS: int = 4
const MAX_FOSSILS: int = 6
const DAILY_CLAMS: int = 4
const ROCK_COMBO_WINDOW_MS: int = 10000
const MONEY_ROCK_SEQ: Array[int] = [100, 200, 300, 500, 1000, 2000, 4000, 8000]

var daily_day_key: int = -1
var money_rock_id: String = ""
var rock_hits_today: Dictionary = {} # rock_pid -> int (0..8)
var rock_combo_start_ms: Dictionary = {} # rock_pid -> int ms (transient runtime window)
var tree_chops_today: Dictionary = {} # tree_pid -> int (0..3)
var glow_spot_day: int = -1


func reset_fresh(_seed: int = 0) -> void:
	daily_day_key = -1
	money_rock_id = ""
	rock_hits_today.clear()
	rock_combo_start_ms.clear()
	tree_chops_today.clear()
	glow_spot_day = -1


func on_day_rollover(tile_map: IsleTileMapScript, world_seed: int, day_key: int) -> Dictionary:
	var summary := {"rocks_respawned": 0, "fossils_added": 0, "clams_added": 0, "glow_spawned": false, "money_trees_grown": 0}
	if tile_map == null:
		return summary
	daily_day_key = day_key
	rock_hits_today.clear()
	rock_combo_start_ms.clear()
	tree_chops_today.clear()

	# 1. Grow planted Money Tree saplings (+1 day -> matures at day 3 into 3 Bell bags!)
	var to_mature: Array[String] = []
	for pid_k in tile_map.placements.keys():
		var p := tile_map.placements[pid_k] as Dictionary
		if String(p.get("kind", "")) == "money_tree_sapling":
			var age := int(p.get("age_days", 0)) + 1
			p["age_days"] = age
			if age >= 3:
				to_mature.append(String(pid_k))
			else:
				tile_map.placements[pid_k] = p
	for mpid in to_mature:
		var sp := tile_map.placements[mpid] as Dictionary
		sp["kind"] = "money_tree"
		sp["bags_left"] = 3
		tile_map.placements[mpid] = sp
		summary["money_trees_grown"] = int(summary["money_trees_grown"]) + 1

	# 2. Respawn at most 1 smashed rock per day up to TARGET_ROCKS (6)
	var rock_ids := _get_rock_ids(tile_map)
	if rock_ids.size() < TARGET_ROCKS:
		var spot := _find_clear_grass_spot(tile_map, world_seed, day_key, "rock_respawn", true)
		if spot.x >= 0:
			var rpid := "rock_d%d_%d_%d" % [day_key, spot.x, spot.y]
			if tile_map.add_placement({"id": rpid, "kind": "rock", "cx": spot.x, "cz": spot.y, "w": 1, "h": 1, "blocking": true}):
				rock_ids.append(rpid)
				summary["rocks_respawned"] = 1

	# 3. Pick daily Money Rock deterministically among existing rocks
	rock_ids.sort()
	if not rock_ids.is_empty():
		var rng_r := IsleRngScript.for_stream(world_seed, "money_rock", day_key)
		money_rock_id = rock_ids[rng_r.randi_range(0, rock_ids.size() - 1)]
	else:
		money_rock_id = ""

	# 4. Daily Glowing Spot (replace stale un-dug glow spot from previous day)
	var old_glows: Array[String] = []
	for pid_k in tile_map.placements.keys():
		var k := String((tile_map.placements[pid_k] as Dictionary).get("kind", ""))
		if k == "glow_spot" or k == "glow_hole":
			old_glows.append(String(pid_k))
	for og in old_glows:
		tile_map.remove_placement(og)
	var gspot := _find_clear_grass_spot(tile_map, world_seed, day_key, "glow_spot", false)
	if gspot.x >= 0:
		tile_map.add_placement({"id": "glow_d%d" % day_key, "kind": "glow_spot", "cx": gspot.x, "cz": gspot.y, "w": 1, "h": 1, "blocking": false})
		glow_spot_day = day_key
		summary["glow_spawned"] = true

	# 5. Daily 4 Star-Crack Fossils (capped at MAX_FOSSILS = 6 across days)
	var cur_fossils := _count_kind(tile_map, "fossil_spot")
	var want_f := mini(DAILY_FOSSILS, maxi(0, MAX_FOSSILS - cur_fossils))
	for fi in range(want_f):
		var fspot := _find_clear_grass_spot(tile_map, world_seed, day_key * 13 + fi, "fossil_spot", false)
		if fspot.x >= 0:
			var fpid := "fossil_d%d_%d" % [day_key, fi]
			if tile_map.add_placement({"id": fpid, "kind": "fossil_spot", "cx": fspot.x, "cz": fspot.y, "w": 1, "h": 1, "blocking": false}):
				summary["fossils_added"] = int(summary["fossils_added"]) + 1

	# 6. Beach Manila Clam water-spurts
	var cur_clams := _count_kind(tile_map, "clam_spurt")
	var want_c := maxi(0, DAILY_CLAMS - cur_clams)
	var rng_c := IsleRngScript.for_stream(world_seed, "clam_spurts", day_key)
	for ci in range(want_c):
		var cspot := _find_clear_beach_spot(tile_map, rng_c)
		if cspot.x >= 0:
			var cpid := "clam_d%d_%d_%d" % [day_key, cspot.x, cspot.y]
			if tile_map.add_placement({"id": cpid, "kind": "clam_spurt", "cx": cspot.x, "cz": cspot.y, "w": 1, "h": 1, "blocking": false}):
				summary["clams_added"] = int(summary["clams_added"]) + 1

	return summary


func hit_rock(
	rock_pid: String,
	tile_map: IsleTileMapScript,
	pockets: IslePocketsScript,
	stamina: IsleStaminaScript,
	trees: IsleTreesScript,
	wallet: IsleWalletScript,
	db: IsleContentDBScript,
	nook_miles: IsleNookMilesScript,
	now_ms: int,
	world_seed: int
) -> Dictionary:
	if tile_map == null or not tile_map.placements.has(rock_pid):
		return {"ok": false, "reason": "not_found"}
	var rp := tile_map.placements[rock_pid] as Dictionary
	if String(rp.get("kind", "")) != "rock":
		return {"ok": false, "reason": "not_rock"}
	var eq := IsleToolRingScript.get_equipped_tool_info(pockets, db)
	var tk := String(eq.get("tool_kind", ""))
	if tk != "shovel" and tk != "axe":
		return {"ok": false, "reason": "need_shovel_or_axe"}

	var rx := int(rp.get("cx", 0))
	var rz := int(rp.get("cz", 0))

	# Fruit stamina > 0: SMASHES the rock cleanly (1 stamina, drops 1 stone, respawns 1/day)!
	if stamina != null and stamina.current > 0:
		stamina.consume(1)
		tile_map.remove_placement(rock_pid)
		rock_hits_today.erase(rock_pid)
		rock_combo_start_ms.erase(rock_pid)
		var drop_c := Vector2i(rx, rz)
		if trees != null:
			trees.spawn_ground_item(drop_c.x, drop_c.y, "stone", 1)
		var dur_s := IsleToolRingScript.consume_equipped_durability(pockets, db, nook_miles)
		return {"ok": true, "smashed": true, "item_id": "stone", "tool_broke": bool(dur_s.get("broke", false))}

	# Timed 10-second 8-hit combo!
	var hits_done := int(rock_hits_today.get(rock_pid, 0))
	if hits_done >= 8:
		return {"ok": false, "reason": "rock_exhausted"}
	if hits_done == 0:
		rock_combo_start_ms[rock_pid] = now_ms
	else:
		var t0 := int(rock_combo_start_ms.get(rock_pid, now_ms))
		if now_ms - t0 > ROCK_COMBO_WINDOW_MS:
			rock_hits_today[rock_pid] = 8 # Window expired for today!
			return {"ok": false, "reason": "combo_window_expired"}

	# Ensure at least one free surrounding cell for drop (or wallet/ABD for money rock)
	var is_money := (rock_pid == money_rock_id)
	var free_cells := trees.find_free_drop_cells(rx, rz, 1) if trees != null else []
	if free_cells.is_empty() and not is_money:
		return {"ok": false, "reason": "surrounding_blocked"}

	var hit_idx := hits_done # 0..7
	rock_hits_today[rock_pid] = hits_done + 1
	var dur := IsleToolRingScript.consume_equipped_durability(pockets, db, nook_miles)

	if is_money:
		var bells_amt := MONEY_ROCK_SEQ[hit_idx]
		var dropped_cell := Vector2i(-1, -1)
		if not free_cells.is_empty():
			dropped_cell = free_cells[0]
			var bag_id := "bells_bag_1000" if bells_amt >= 1000 else "bells_bag_1000"
			tile_map.add_placement({
				"id": "mrock_%d_%d_%d" % [daily_day_key, hit_idx, now_ms],
				"kind": "ground_item",
				"cx": dropped_cell.x,
				"cz": dropped_cell.y,
				"w": 1,
				"h": 1,
				"blocking": false,
				"item_id": bag_id,
				"qty": 1,
				"bells_amount": bells_amt,
			})
		elif wallet != null:
			wallet.add_pocket_bells(bells_amt, true)
		if nook_miles != null:
			nook_miles.record_stat("rocks_hit", 1)
			if hit_idx == 7:
				nook_miles.record_stat("money_rock_8_hits", 1)
		return {
			"ok": true,
			"is_money_rock": true,
			"hit_num": hit_idx + 1,
			"bells": bells_amt,
			"drop_cell": dropped_cell,
			"tool_broke": bool(dur.get("broke", false)),
		}

	# Mineral rock drop
	var rng := IsleRngScript.for_stream(world_seed, "rock_drop_%s" % rock_pid, daily_day_key * 16 + hit_idx)
	var r := rng.randf()
	var mineral := "stone"
	if r < 0.02:
		mineral = "gold_nugget"
	elif r < 0.24:
		mineral = "iron_nugget"
	elif r < 0.52:
		mineral = "clay"
	var dc: Vector2i = free_cells[0]
	trees.spawn_ground_item(dc.x, dc.y, mineral, 1)
	if nook_miles != null:
		nook_miles.record_stat("rocks_hit", 1)
	return {
		"ok": true,
		"is_money_rock": false,
		"hit_num": hit_idx + 1,
		"item_id": mineral,
		"drop_cell": dc,
		"tool_broke": bool(dur.get("broke", false)),
	}


func shovel_interact(
	cell: Vector2i,
	tile_map: IsleTileMapScript,
	pockets: IslePocketsScript,
	stamina: IsleStaminaScript,
	wallet: IsleWalletScript,
	db: IsleContentDBScript,
	nook_miles: IsleNookMilesScript
) -> Dictionary:
	if tile_map == null or not tile_map.in_bounds(cell.x, cell.y):
		return {"ok": false, "reason": "oob"}
	var eq := IsleToolRingScript.get_equipped_tool_info(pockets, db)
	if String(eq.get("tool_kind", "")) != "shovel":
		return {"ok": false, "reason": "need_shovel"}

	var existing := tile_map.get_any_placement_at(cell.x, cell.y)
	if not existing.is_empty():
		var kind := String(existing.get("kind", ""))
		var pid := String(existing.get("id", ""))
		# 1. Dig Glowing Spot -> 1,000 Bells bag + leaves glow_hole!
		if kind == "glow_spot":
			if not pockets.can_add("bells_bag_1000", 1):
				if wallet != null:
					wallet.add_pocket_bells(1000, true)
				else:
					return {"ok": false, "reason": "pocket_full"}
			else:
				pockets.add_item("bells_bag_1000", 1)
			existing["kind"] = "glow_hole"
			tile_map.placements[pid] = existing
			var dur_g := IsleToolRingScript.consume_equipped_durability(pockets, db, nook_miles)
			return {"ok": true, "action": "dug_glow_spot", "bells": 1000, "hole_id": pid, "tool_broke": bool(dur_g.get("broke", false))}

		# 2. Dig Star-Crack Fossil -> unassessed fossil + hole!
		if kind == "fossil_spot":
			if not pockets.can_add("fossil_unassessed", 1):
				return {"ok": false, "reason": "pocket_full"}
			pockets.add_item("fossil_unassessed", 1)
			existing["kind"] = "hole"
			tile_map.placements[pid] = existing
			var dur_f := IsleToolRingScript.consume_equipped_durability(pockets, db, nook_miles)
			if nook_miles != null:
				nook_miles.record_stat("fossils_dug", 1)
			return {"ok": true, "action": "dug_fossil", "item_id": "fossil_unassessed", "tool_broke": bool(dur_f.get("broke", false))}

		# 3. Dig Beach Manila Clam spurt -> manila_clam!
		if kind == "clam_spurt":
			if not pockets.can_add("manila_clam", 1):
				return {"ok": false, "reason": "pocket_full"}
			pockets.add_item("manila_clam", 1)
			tile_map.remove_placement(pid)
			var dur_c := IsleToolRingScript.consume_equipped_durability(pockets, db, nook_miles)
			if nook_miles != null:
				nook_miles.record_stat("clams_dug", 1)
			return {"ok": true, "action": "dug_clam", "item_id": "manila_clam", "tool_broke": bool(dur_c.get("broke", false))}

		# 4. Fill an existing hole (no durability cost!)
		if kind == "hole" or kind == "glow_hole":
			tile_map.remove_placement(pid)
			return {"ok": true, "action": "filled_hole"}

		# 5. Dig up a tree stump
		if kind == "stump":
			tile_map.remove_placement(pid)
			var dur_st := IsleToolRingScript.consume_equipped_durability(pockets, db, nook_miles)
			return {"ok": true, "action": "dug_stump", "tool_broke": bool(dur_st.get("broke", false))}

		# 6. Dig up a whole tree if fruit stamina > 0!
		if IsleTreesScript.is_tree_kind(kind):
			if stamina == null or stamina.current <= 0:
				return {"ok": false, "reason": "need_stamina_for_tree"}
			stamina.consume(1)
			tile_map.remove_placement(pid)
			var dur_t := IsleToolRingScript.consume_equipped_durability(pockets, db, nook_miles)
			return {"ok": true, "action": "uprooted_tree", "tool_broke": bool(dur_t.get("broke", false))}

		return {"ok": false, "reason": "cell_occupied"}

	# Empty land tile -> dig a fresh hole (no durability cost on empty dirt!)
	var g := tile_map.get_ground(cell.x, cell.y)
	if g != IsleTileMapScript.Ground.GRASS and g != IsleTileMapScript.Ground.BEACH:
		return {"ok": false, "reason": "cannot_dig_here"}
	if tile_map.get_path(cell.x, cell.y) != IsleTileMapScript.PathKind.NONE:
		return {"ok": false, "reason": "cannot_dig_path"}
	var hpid := "hole_%d_%d" % [cell.x, cell.y]
	tile_map.add_placement({"id": hpid, "kind": "hole", "cx": cell.x, "cz": cell.y, "w": 1, "h": 1, "blocking": false})
	return {"ok": true, "action": "dug_hole", "hole_id": hpid}


static func compute_money_tree_bag_value(buried_amount: int, world_seed: int, salt: int) -> int:
	## Exact ACNH Money Tree payout formula:
	##   <= 10,000 Bells -> 100% chance each of 3 bags = buried_amount
	##   >  10,000 Bells -> 30% chance each of 3 bags = buried_amount, 70% chance each = 10,000 Bells!
	var amt := clampi(buried_amount, 100, 99000)
	if amt <= 10000:
		return amt
	var rng := IsleRngScript.for_stream(world_seed, "money_tree_roll", salt)
	if rng.randf() < 0.30:
		return amt
	return 10000


func bury_bells_in_glow_hole(
	hole_pid: String,
	slot_idx: int,
	tile_map: IsleTileMapScript,
	pockets: IslePocketsScript,
	db: IsleContentDBScript,
	world_seed: int
) -> Dictionary:
	if tile_map == null or pockets == null or not tile_map.placements.has(hole_pid):
		return {"ok": false, "reason": "no_glow_hole"}
	var hp := tile_map.placements[hole_pid] as Dictionary
	if String(hp.get("kind", "")) != "glow_hole":
		return {"ok": false, "reason": "not_glow_hole"}
	var sd := pockets.get_slot(slot_idx)
	var iid := String(sd.get("id", ""))
	if not iid.begins_with("bells_bag_"):
		return {"ok": false, "reason": "need_bells_bag"}
	var amt := int(db.get_item(iid).get("bells_value", 1000))
	pockets.remove_slot(slot_idx, 1)
	var bag_val := compute_money_tree_bag_value(amt, world_seed, daily_day_key * 101 + int(hp.get("cx", 0)))
	hp["kind"] = "money_tree_sapling"
	hp["blocking"] = true
	hp["buried_amount"] = amt
	hp["bag_value"] = bag_val
	hp["age_days"] = 0
	tile_map.placements[hole_pid] = hp
	return {"ok": true, "buried_amount": amt, "bag_value": bag_val, "sapling_id": hole_pid}


func shake_money_tree(tree_pid: String, tile_map: IsleTileMapScript, wallet: IsleWalletScript) -> Dictionary:
	if tile_map == null or not tile_map.placements.has(tree_pid):
		return {"ok": false, "reason": "not_found"}
	var tp := tile_map.placements[tree_pid] as Dictionary
	if String(tp.get("kind", "")) != "money_tree":
		return {"ok": false, "reason": "not_money_tree"}
	var bags := int(tp.get("bags_left", 0))
	if bags <= 0:
		return {"ok": false, "reason": "already_harvested"}
	var bag_val := int(tp.get("bag_value", 1000))
	var total := bag_val * bags
	if wallet != null:
		wallet.add_pocket_bells(total, true)
	# After harvesting once, Money Tree becomes a permanent regular hardwood tree (exact ACNH rule!)
	tp["kind"] = "hardwood_tree"
	tp["bags_left"] = 0
	tile_map.placements[tree_pid] = tp
	return {"ok": true, "bags": bags, "bag_value": bag_val, "total_bells": total}


func chop_tree(
	tree_pid: String,
	tile_map: IsleTileMapScript,
	pockets: IslePocketsScript,
	trees: IsleTreesScript,
	db: IsleContentDBScript,
	nook_miles: IsleNookMilesScript,
	world_seed: int
) -> Dictionary:
	if tile_map == null or not tile_map.placements.has(tree_pid):
		return {"ok": false, "reason": "not_found"}
	var tp := tile_map.placements[tree_pid] as Dictionary
	if not IsleTreesScript.is_tree_kind(String(tp.get("kind", ""))):
		return {"ok": false, "reason": "not_tree"}
	var eq := IsleToolRingScript.get_equipped_tool_info(pockets, db)
	if String(eq.get("tool_kind", "")) != "axe":
		return {"ok": false, "reason": "need_axe"}

	var chops := int(tree_chops_today.get(tree_pid, 0))
	if chops >= 3 and not bool(eq.get("felling", false)):
		return {"ok": false, "reason": "tree_wood_exhausted"}

	var tx := int(tp.get("cx", 0))
	var tz := int(tp.get("cz", 0))
	var felled := false
	var wood_id := ""
	var drop_cell := Vector2i(-1, -1)

	if chops < 3:
		var free_c := trees.find_free_drop_cells(tx, tz, 1) if trees != null else []
		if not free_c.is_empty():
			var rng := IsleRngScript.for_stream(world_seed, "chop_%s" % tree_pid, daily_day_key * 8 + chops)
			var woods := ["wood_soft", "wood_normal", "wood_hard"]
			wood_id = woods[rng.randi_range(0, 2)]
			drop_cell = free_c[0]
			trees.spawn_ground_item(drop_cell.x, drop_cell.y, wood_id, 1)
			if nook_miles != null:
				nook_miles.record_stat("wood_chopped", 1)

	chops += 1
	tree_chops_today[tree_pid] = chops
	var dur := IsleToolRingScript.consume_equipped_durability(pockets, db, nook_miles)

	if chops >= 3 and bool(eq.get("felling", false)):
		felled = true
		tp["kind"] = "stump"
		tp["blocking"] = true
		tile_map.placements[tree_pid] = tp
		if nook_miles != null:
			nook_miles.record_stat("trees_chopped", 1)

	return {
		"ok": true,
		"chops": chops,
		"wood_id": wood_id,
		"drop_cell": drop_cell,
		"felled": felled,
		"tool_broke": bool(dur.get("broke", false)),
	}


static func try_vault_river(player_cell: Vector2i, facing_dir: Vector2i, tile_map: IsleTileMapScript, pockets: IslePocketsScript, db: IsleContentDBScript) -> Dictionary:
	var eq := IsleToolRingScript.get_equipped_tool_info(pockets, db)
	if String(eq.get("tool_kind", "")) != "vault_pole":
		return {"ok": false, "reason": "need_vault_pole"}
	var dir := Vector2i(clampi(facing_dir.x, -1, 1), clampi(facing_dir.y, -1, 1))
	if dir == Vector2i.ZERO:
		dir = Vector2i(0, 1)
	var step1 := player_cell + dir
	if not tile_map.in_bounds(step1.x, step1.y) or tile_map.get_ground(step1.x, step1.y) != IsleTileMapScript.Ground.RIVER:
		return {"ok": false, "reason": "no_river_ahead"}
	var base_el: int = tile_map.get_height(player_cell.x, player_cell.y)
	for dist in range(2, 6):
		var dst: Vector2i = player_cell + dir * dist
		if not tile_map.in_bounds(dst.x, dst.y):
			break
		if tile_map.get_ground(dst.x, dst.y) == IsleTileMapScript.Ground.RIVER:
			continue
		if tile_map.get_walkable_land(dst.x, dst.y) and tile_map.get_height(dst.x, dst.y) == base_el:
			return {"ok": true, "target_cell": dst}
		break
	return {"ok": false, "reason": "no_landing_spot"}


static func try_climb_cliff(player_cell: Vector2i, facing_dir: Vector2i, tile_map: IsleTileMapScript, pockets: IslePocketsScript, db: IsleContentDBScript) -> Dictionary:
	var eq := IsleToolRingScript.get_equipped_tool_info(pockets, db)
	if String(eq.get("tool_kind", "")) != "ladder":
		return {"ok": false, "reason": "need_ladder"}
	var dir := Vector2i(clampi(facing_dir.x, -1, 1), clampi(facing_dir.y, -1, 1))
	if dir == Vector2i.ZERO:
		dir = Vector2i(0, -1)
	var cur_el: int = tile_map.get_height(player_cell.x, player_cell.y)
	for dist: int in [1, 2]:
		var dst: Vector2i = player_cell + dir * dist
		if not tile_map.in_bounds(dst.x, dst.y):
			continue
		var dst_el: int = tile_map.get_height(dst.x, dst.y)
		if absi(dst_el - cur_el) == 1 and tile_map.get_walkable_land(dst.x, dst.y):
			return {"ok": true, "target_cell": dst, "direction": "up" if dst_el > cur_el else "down"}
	return {"ok": false, "reason": "no_cliff_ahead"}


func _get_rock_ids(tile_map: IsleTileMapScript) -> Array[String]:
	var out: Array[String] = []
	for k in tile_map.placements.keys():
		if String((tile_map.placements[k] as Dictionary).get("kind", "")) == "rock":
			out.append(String(k))
	return out


func _count_kind(tile_map: IsleTileMapScript, kind_name: String) -> int:
	var n := 0
	for pv in tile_map.placements.values():
		if String((pv as Dictionary).get("kind", "")) == kind_name:
			n += 1
	return n


func _find_clear_grass_spot(tile_map: IsleTileMapScript, world_seed: int, salt: int, tag: String, need_3x3_clear: bool) -> Vector2i:
	var rng := IsleRngScript.for_stream(world_seed, tag, salt)
	for _a in range(160):
		var cx := rng.randi_range(12, IsleTileMapScript.WIDTH - 13)
		var cz := rng.randi_range(12, IsleTileMapScript.HEIGHT - 16)
		if tile_map.get_ground(cx, cz) != IsleTileMapScript.Ground.GRASS:
			continue
		if tile_map.get_path(cx, cz) != IsleTileMapScript.PathKind.NONE:
			continue
		if not tile_map.get_any_placement_at(cx, cz).is_empty():
			continue
		if need_3x3_clear:
			var ok3 := true
			var el: int = tile_map.get_height(cx, cz)
			for dz in range(-1, 2):
				for dx in range(-1, 2):
					if tile_map.get_ground(cx + dx, cz + dz) != IsleTileMapScript.Ground.GRASS or tile_map.get_height(cx + dx, cz + dz) != el:
						ok3 = false
						break
					if not tile_map.get_any_placement_at(cx + dx, cz + dz).is_empty():
						ok3 = false
						break
				if not ok3:
					break
			if not ok3:
				continue
		return Vector2i(cx, cz)
	return Vector2i(-1, -1)


func _find_clear_beach_spot(tile_map: IsleTileMapScript, rng: Variant) -> Vector2i:
	for _a in range(120):
		var cx: int = int(rng.randi_range(6, IsleTileMapScript.WIDTH - 7))
		var cz: int = int(rng.randi_range(12, IsleTileMapScript.HEIGHT - 6))
		if tile_map.get_ground(cx, cz) == IsleTileMapScript.Ground.BEACH and tile_map.get_any_placement_at(cx, cz).is_empty():
			return Vector2i(cx, cz)
	return Vector2i(-1, -1)


func to_dict() -> Dictionary:
	return {
		"_v": 1,
		"daily_day_key": daily_day_key,
		"money_rock_id": money_rock_id,
		"rock_hits_today": rock_hits_today.duplicate(true),
		"tree_chops_today": tree_chops_today.duplicate(true),
		"glow_spot_day": glow_spot_day,
	}


func from_dict(d: Dictionary) -> void:
	reset_fresh(0)
	daily_day_key = int(d.get("daily_day_key", -1))
	money_rock_id = String(d.get("money_rock_id", ""))
	glow_spot_day = int(d.get("glow_spot_day", -1))
	var rh := d.get("rock_hits_today", {}) as Dictionary
	for k in rh.keys():
		rock_hits_today[String(k)] = clampi(int(rh[k]), 0, 8)
	var tc := d.get("tree_chops_today", {}) as Dictionary
	for k in tc.keys():
		tree_chops_today[String(k)] = clampi(int(tc[k]), 0, 3)


func validate_state() -> Array[String]:
	var errs: Array[String] = []
	for k in rock_hits_today.keys():
		var v := int(rock_hits_today[k])
		if v < 0 or v > 8:
			errs.append("invalid_rock_hits")
			break
	return errs
