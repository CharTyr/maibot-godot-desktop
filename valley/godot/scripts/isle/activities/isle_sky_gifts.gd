extends RefCounted
class_name IsleSkyGifts
## ACNH Daily Beach Message Bottle (unlearned DIY recipe card) & 5-minute Floating Balloon Presents.
## Balloons drift east/west across the island with a ground shadow; Slingshot pops them onto land
## (or splashes if landing over water/obstacles with no free 3x3 drop spot!).

const IsleTileMapScript = preload("res://scripts/isle/world/isle_tile_map.gd")
const IslePocketsScript = preload("res://scripts/isle/player/isle_pockets.gd")
const IsleWalletScript = preload("res://scripts/isle/player/isle_wallet.gd")
const IsleTreesScript = preload("res://scripts/isle/activities/isle_trees.gd")
const IsleDiyScript = preload("res://scripts/isle/activities/isle_diy.gd")
const IsleToolRingScript = preload("res://scripts/isle/player/isle_tool_ring.gd")
const IsleContentDBScript = preload("res://scripts/isle/core/isle_content_db.gd")
const IsleNookMilesScript = preload("res://scripts/isle/meta/isle_nook_miles.gd")
const IsleRngScript = preload("res://scripts/isle/core/isle_rng.gd")

const BALLOON_COLORS: Array[String] = ["red", "blue", "yellow", "green"]

var bottle_day: int = -1
var bottle_collected: bool = false
var bottle_placement_id: String = ""
var bottle_recipe_id: String = ""

var balloon_active: bool = false
var balloon_color: String = "red"
var balloon_cell_f: Vector2 = Vector2(10.0, 56.0)
var balloon_dir_x: float = 1.0
var balloon_last_slot_5m: int = -1
var balloons_popped: int = 0


func reset_fresh(_seed: int = 0) -> void:
	bottle_day = -1
	bottle_collected = false
	bottle_placement_id = ""
	bottle_recipe_id = ""
	balloon_active = false
	balloon_color = "red"
	balloon_cell_f = Vector2(10.0, 56.0)
	balloon_dir_x = 1.0
	balloon_last_slot_5m = -1
	balloons_popped = 0


func spawn_daily_bottle(tile_map: IsleTileMapScript, diy: IsleDiyScript, db: IsleContentDBScript, world_seed: int, day_key: int, seasonal_events: Variant = null, clock: Variant = null) -> Dictionary:
	if tile_map == null or db == null:
		return {"ok": false}
	if bottle_day == day_key:
		return {"ok": true, "already_spawned": true}
	# Remove stale previous-day uncollected bottle
	if not bottle_placement_id.is_empty() and tile_map.placements.has(bottle_placement_id):
		tile_map.remove_placement(bottle_placement_id)
	bottle_day = day_key
	bottle_collected = false
	bottle_placement_id = ""

	var beach_cells: Array[Vector2i] = []
	for cz in range(12, IsleTileMapScript.HEIGHT - 6):
		for cx in range(6, IsleTileMapScript.WIDTH - 6):
			if tile_map.get_ground(cx, cz) == IsleTileMapScript.Ground.BEACH and tile_map.get_any_placement_at(cx, cz).is_empty():
				beach_cells.append(Vector2i(cx, cz))
	if beach_cells.is_empty():
		# Lake District fallback: wash ashore along southern lakefront pebble/grass banks reachable on foot from plaza
		var reachable_land: Dictionary = {}
		var seed_c := tile_map.get_plaza_origin() + Vector2i(2, 4)
		if tile_map.in_bounds(seed_c.x, seed_c.y) and tile_map.get_walkable_land(seed_c.x, seed_c.y):
			var q: Array[Vector2i] = [seed_c]
			reachable_land[seed_c] = true
			var qi := 0
			while qi < q.size():
				var cur := q[qi]
				qi += 1
				var cur_h := tile_map.get_height(cur.x, cur.y)
				for d4 in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
					var nxt: Vector2i = cur + d4
					if not tile_map.in_bounds(nxt.x, nxt.y) or reachable_land.has(nxt):
						continue
					if tile_map.get_walkable_land(nxt.x, nxt.y) and absi(tile_map.get_height(nxt.x, nxt.y) - cur_h) <= 1:
						reachable_land[nxt] = true
						q.append(nxt)
		var all_shore: Array[Vector2i] = []
		for cz in range(66, IsleTileMapScript.HEIGHT - 3):
			for cx in range(12, IsleTileMapScript.WIDTH - 12):
				var g := tile_map.get_ground(cx, cz)
				if g not in [IsleTileMapScript.Ground.ROCK_SHORE, IsleTileMapScript.Ground.GRASS]:
					continue
				if tile_map.get_height(cx, cz) > 1 or not tile_map.get_walkable_land(cx, cz) or not tile_map.get_any_placement_at(cx, cz).is_empty():
					continue
				var touches_lake := false
				for nb in [Vector2i(cx, cz + 1), Vector2i(cx, cz - 1), Vector2i(cx - 1, cz), Vector2i(cx + 1, cz)]:
					if tile_map.in_bounds(nb.x, nb.y) and tile_map.get_ground(nb.x, nb.y) == IsleTileMapScript.Ground.SEA:
						touches_lake = true
						break
				if touches_lake:
					var cell_v := Vector2i(cx, cz)
					all_shore.append(cell_v)
					if reachable_land.is_empty() or reachable_land.has(cell_v):
						beach_cells.append(cell_v)
		if beach_cells.is_empty():
			beach_cells = all_shore
	if beach_cells.is_empty():
		return {"ok": false, "reason": "no_beach_spot"}

	var rng := IsleRngScript.for_stream(world_seed, "daily_bottle", day_key)
	var spot := beach_cells[rng.randi_range(0, beach_cells.size() - 1)]
	var inc_cook := (diy != null and bool(diy.get("cooking_unlocked")))
	var pool: Array[String] = diy.get_unlearned_recipe_ids(false, inc_cook) if diy != null else []
	if pool.is_empty():
		if diy != null:
			pool = diy.get_all_droppable_recipe_ids(inc_cook)
		else:
			for r in db.recipes:
				var cand_r := String((r as Dictionary).get("id", ""))
				if not cand_r.is_empty() and not IsleDiyScript.PROGRESSION_LOCKED_RECIPES.has(cand_r):
					pool.append(cand_r)
	var rid := pool[rng.randi_range(0, pool.size() - 1)] if not pool.is_empty() else "diy_wooden_chair"
	if seasonal_events != null and clock != null and seasonal_events.has_method("is_cherry_blossom_active") and bool(seasonal_events.call("is_cherry_blossom_active", clock)):
		var cb_pool: Array = seasonal_events.call("get_unlearned_cherry_blossom_diys", diy, db) as Array
		if not cb_pool.is_empty() and rng.randf() < 0.35:
			rid = String(cb_pool[rng.randi_range(0, cb_pool.size() - 1)])
	var pid := "bottle_d%d" % day_key
	tile_map.add_placement({
		"id": pid,
		"kind": "message_bottle",
		"cx": spot.x,
		"cz": spot.y,
		"w": 1,
		"h": 1,
		"blocking": false,
		"recipe_id": rid,
	})
	bottle_placement_id = pid
	bottle_recipe_id = rid
	return {"ok": true, "placement_id": pid, "cell": spot, "recipe_id": rid}


func pickup_bottle(pid: String, tile_map: IsleTileMapScript, pockets: IslePocketsScript) -> Dictionary:
	if tile_map == null or pockets == null or not tile_map.placements.has(pid):
		return {"ok": false, "reason": "not_found"}
	var p := tile_map.placements[pid] as Dictionary
	if String(p.get("kind", "")) != "message_bottle":
		return {"ok": false, "reason": "not_bottle"}
	var rid := String(p.get("recipe_id", bottle_recipe_id))
	var meta := {"recipe_id": rid}
	if not pockets.can_add("diy_recipe_card", 1, "", meta):
		return {"ok": false, "reason": "pocket_full"}
	pockets.add_item("diy_recipe_card", 1, -1, "", meta)
	tile_map.remove_placement(pid)
	bottle_collected = true
	if bottle_placement_id == pid:
		bottle_placement_id = ""
	return {"ok": true, "recipe_id": rid}


func tick_balloon(delta: float, local_unix_sec: int, world_seed: int, tile_map: IsleTileMapScript, local_hour: int = -1) -> void:
	if balloon_active:
		balloon_cell_f.x += balloon_dir_x * 1.15 * delta
		if balloon_cell_f.x < 4.0 or balloon_cell_f.x > float(IsleTileMapScript.WIDTH - 5):
			balloon_active = false
		return
	# Authentic ACNH :x4 / :x9 5-minute coastal arrival slots (strictly monotonic so rollback never respawns!)
	var slot_5m := int(floor(float(local_unix_sec - 240) / 300.0))
	if balloon_last_slot_5m < 0:
		# Initialize baseline without spawning mid-slot; only spawn immediately if inside the :x4/:x9 arrival minute!
		var min_in_5 := posmod(int(floor(float(local_unix_sec) / 60.0)), 5)
		balloon_last_slot_5m = slot_5m
		if min_in_5 == 4:
			spawn_balloon_now(world_seed, slot_5m, tile_map, -1.0, local_hour)
		return
	if slot_5m > balloon_last_slot_5m:
		balloon_last_slot_5m = slot_5m
		spawn_balloon_now(world_seed, slot_5m, tile_map, -1.0, local_hour)


func spawn_balloon_now(world_seed: int, salt: int, tile_map: IsleTileMapScript = null, override_z: float = -1.0, local_hour: int = -1) -> Dictionary:
	var rng := IsleRngScript.for_stream(world_seed, "balloon_spawn", salt)
	balloon_active = true
	balloon_color = BALLOON_COLORS[rng.randi_range(0, BALLOON_COLORS.size() - 1)]
	# Authentic ACNH Day/Night Wind Reversal: 06:00-17:59 blows from one coast, 18:00-05:59 reverses!
	var from_west := (salt % 2 == 0)
	if local_hour >= 0:
		var day_from_west := ((world_seed & 1) == 0)
		var is_daytime := (local_hour >= 6 and local_hour < 18)
		from_west = day_from_west if is_daytime else (not day_from_west)
	balloon_dir_x = 1.0 if from_west else -1.0
	var bz := override_z
	if bz < 0.0:
		if tile_map != null:
			var po := tile_map.get_plaza_origin()
			bz = clampf(float(po.y + rng.randi_range(-10, 12)), 20.0, float(IsleTileMapScript.HEIGHT - 20))
		else:
			bz = float(rng.randi_range(28, 70))
	balloon_cell_f = Vector2(10.0 if from_west else float(IsleTileMapScript.WIDTH - 11), bz)
	return {"ok": true, "color": balloon_color, "cell_f": balloon_cell_f, "dir_x": balloon_dir_x}


func shoot_balloon(player_cell: Vector2i, pockets: IslePocketsScript, tile_map: IsleTileMapScript, trees: IsleTreesScript, db: IsleContentDBScript, nook_miles: IsleNookMilesScript, world_seed: int) -> Dictionary:
	if not balloon_active:
		return {"ok": false, "reason": "no_balloon"}
	var eq := IsleToolRingScript.get_equipped_tool_info(pockets, db)
	if String(eq.get("tool_kind", "")) != "slingshot":
		return {"ok": false, "reason": "need_slingshot"}
	var bc := Vector2i(int(round(balloon_cell_f.x)), int(round(balloon_cell_f.y)))
	var dist := Vector2(float(bc.x - player_cell.x), float(bc.y - player_cell.y)).length()
	if dist > 6.5:
		return {"ok": false, "reason": "too_far", "dist": dist}

	if tile_map.write_fence:
		return {"ok": false, "reason": "map_write_fenced"}

	var col := balloon_color
	# Find safe land cell inside 3x3 around balloon shadow BEFORE mutating balloon state!
	var drop_spots: Array[Vector2i] = []
	if tile_map.get_walkable_land(bc.x, bc.y) and tile_map.get_any_placement_at(bc.x, bc.y).is_empty():
		drop_spots.append(bc)
	elif trees != null:
		drop_spots = trees.find_free_drop_cells(bc.x, bc.y, 1)

	if drop_spots.is_empty():
		balloon_active = false
		balloons_popped += 1
		var dur_sp := IsleToolRingScript.consume_equipped_durability(pockets, db, nook_miles)
		if nook_miles != null:
			nook_miles.record_stat("balloons_popped", 1)
		return {"ok": true, "popped": true, "splashed": true, "color": col, "tool_broke": bool(dur_sp.get("broke", false))}

	var dc := drop_spots[0]
	var next_pop := balloons_popped + 1
	var rng := IsleRngScript.for_stream(world_seed, "balloon_loot", next_pop)
	var meta := {"color": col, "loot_seed": rng.randi_range(1, 999999)}
	var pid := "present_%d_%d_%d" % [next_pop, dc.x, dc.y]
	var placed := tile_map.add_placement({
		"id": pid,
		"kind": "ground_item",
		"cx": dc.x,
		"cz": dc.y,
		"w": 1,
		"h": 1,
		"blocking": false,
		"item_id": "balloon_present",
		"qty": 1,
		"meta": meta,
	})
	if not placed:
		return {"ok": false, "reason": "drop_placement_failed"}
	balloon_active = false
	balloons_popped = next_pop
	var dur := IsleToolRingScript.consume_equipped_durability(pockets, db, nook_miles)
	if nook_miles != null:
		nook_miles.record_stat("balloons_popped", 1)
	return {"ok": true, "popped": true, "splashed": false, "color": col, "drop_cell": dc, "placement_id": pid, "tool_broke": bool(dur.get("broke", false))}


func open_present(slot_idx: int, pockets: IslePocketsScript, wallet: IsleWalletScript, diy: IsleDiyScript, db: IsleContentDBScript, world_seed: int, seasonal_events: Variant = null, clock: Variant = null) -> Dictionary:
	if pockets == null or db == null:
		return {"ok": false, "reason": "missing_dep"}
	var sd := pockets.get_slot(slot_idx)
	if sd.is_empty() or String(sd.get("id", "")) != "balloon_present":
		return {"ok": false, "reason": "not_present"}
	var meta := sd.get("meta", {}) as Dictionary
	var col := String(meta.get("color", "red"))
	var salt := int(meta.get("loot_seed", balloons_popped + 17))
	var rng := IsleRngScript.for_stream(world_seed, "present_open", salt)

	# Remove present first in a simulated/clean slot swap so opening works even on full 20/40 pocket!
	var reward_id := ""
	var reward_qty := 1
	var reward_meta := {}
	var roll := rng.randf()
	if col == "yellow" or roll < 0.28:
		var bags := ["bells_bag_1000", "bells_bag_10000"]
		reward_id = bags[0] if rng.randf() < 0.72 else bags[1]
	elif col == "blue" or roll < 0.56:
		var mats := ["clay", "iron_nugget", "stone", "gold_nugget"]
		reward_id = mats[3] if rng.randf() < 0.08 else mats[rng.randi_range(0, 2)]
		reward_qty = 1 if reward_id == "gold_nugget" else 5
	elif roll < 0.78 and diy != null:
		var cb_un: Array = []
		if seasonal_events != null and clock != null and not bool(clock.call("is_clock_rolled_back")) and int(clock.call("get_current_day_key")) >= int(clock.get("high_water_day_key")):
			if seasonal_events.has_method("is_cherry_blossom_active") and bool(seasonal_events.call("is_cherry_blossom_active", clock)):
				cb_un = seasonal_events.call("get_unlearned_cherry_blossom_diys", diy, db) as Array
		if not cb_un.is_empty() and rng.randf() < 0.35:
			reward_id = "diy_recipe_card"
			reward_meta = {"recipe_id": String(cb_un[rng.randi_range(0, cb_un.size() - 1)])}
		else:
			var pool := diy.get_unlearned_recipe_ids(false, bool(diy.get("cooking_unlocked")))
			if not pool.is_empty():
				reward_id = "diy_recipe_card"
				reward_meta = {"recipe_id": pool[rng.randi_range(0, pool.size() - 1)]}
			else:
				var furns_fb := db.get_furniture_drop_pool()
				reward_id = furns_fb[rng.randi_range(0, furns_fb.size() - 1)] if not furns_fb.is_empty() else "furn_wooden_chair"
	else:
		var furns := db.get_furniture_drop_pool()
		reward_id = furns[rng.randi_range(0, furns.size() - 1)] if not furns.is_empty() else "furn_wooden_chair"

	pockets.remove_slot(slot_idx, 1)
	var a_res := pockets.add_item(reward_id, reward_qty, -1, "", reward_meta)
	if not bool(a_res.get("ok", false)):
		# Should never fail since removing 1 slot freed 1 slot; defensive fallback to wallet if Bells
		if reward_id.begins_with("bells_bag_") and wallet != null:
			wallet.credit_bells(int(db.get_item(reward_id).get("bells_value", 1000)), true)
		else:
			return {"ok": false, "reason": "pocket_full"}
	return {"ok": true, "reward_id": reward_id, "qty": reward_qty, "meta": reward_meta}


func to_dict() -> Dictionary:
	return {
		"_v": 1,
		"bottle_day": bottle_day,
		"bottle_collected": bottle_collected,
		"bottle_placement_id": bottle_placement_id,
		"bottle_recipe_id": bottle_recipe_id,
		"balloon_last_slot_5m": balloon_last_slot_5m,
		"balloons_popped": balloons_popped,
	}


func from_dict(d: Dictionary) -> void:
	reset_fresh(0)
	bottle_day = int(d.get("bottle_day", -1))
	bottle_collected = bool(d.get("bottle_collected", false))
	bottle_placement_id = String(d.get("bottle_placement_id", ""))
	bottle_recipe_id = String(d.get("bottle_recipe_id", ""))
	balloon_last_slot_5m = int(d.get("balloon_last_slot_5m", -1))
	balloons_popped = maxi(0, int(d.get("balloons_popped", 0)))


func validate_state() -> Array[String]:
	var errs: Array[String] = []
	if balloons_popped < 0:
		errs.append("negative_balloons_popped")
	return errs
