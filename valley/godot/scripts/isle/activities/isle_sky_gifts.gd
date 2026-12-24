extends RefCounted
class_name IsleSkyGifts
## ACNH Daily Beach Message Bottle (unlearned DIY recipe card) & Wrapped Present Opener.

const IsleTileMapScript = preload("res://scripts/isle/world/isle_tile_map.gd")
const IslePocketsScript = preload("res://scripts/isle/player/isle_pockets.gd")
const IsleWalletScript = preload("res://scripts/isle/player/isle_wallet.gd")
const IsleDiyScript = preload("res://scripts/isle/activities/isle_diy.gd")
const IsleContentDBScript = preload("res://scripts/isle/core/isle_content_db.gd")
const IsleRngScript = preload("res://scripts/isle/core/isle_rng.gd")

const DIRS_4: Array[Vector2i] = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]

var bottle_day: int = -1
var bottle_collected: bool = false
var bottle_placement_id: String = ""
var bottle_recipe_id: String = ""

# Legacy balloon fields kept for save & kernel compatibility (balloon spawning/shooting retired).
var balloon_active: bool = false
var balloon_color: String = "red"
var balloon_cell_f: Vector2 = Vector2(10.0, 56.0)
var balloon_dir_x: float = 1.0
var balloon_last_slot_5m: int = -1
var balloons_popped: int = 0
var _import_errors: Array[String] = []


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
	_import_errors.clear()


static func _is_valid_bottle_spot(tile_map: IsleTileMapScript, cx: int, cz: int) -> bool:
	if not tile_map.in_bounds(cx, cz):
		return false
	if not tile_map.get_any_placement_at(cx, cz).is_empty():
		return false
	if tile_map.is_bridge_cell(cx, cz) or not tile_map.get_ramp_at(cx, cz).is_empty():
		return false
	if tile_map.is_boundary_ridge(cx, cz) or tile_map.is_gatehouse_cell(cx, cz):
		return false
	if tile_map.is_plaza_curb_clearance_cell(cx, cz) or tile_map.is_building_doorway_or_apron_cell(cx, cz):
		return false
	return true


func spawn_daily_bottle(tile_map: IsleTileMapScript, diy: IsleDiyScript, db: IsleContentDBScript, world_seed: int, day_key: int, seasonal_events: Variant = null, clock: Variant = null) -> Dictionary:
	if tile_map == null or db == null:
		return {"ok": false, "reason": "missing_dep"}
	if tile_map.write_fence:
		return {"ok": false, "reason": "map_write_fenced"}
	if bottle_day == day_key:
		return {"ok": true, "already_spawned": true}

	var beach_cells: Array[Vector2i] = []
	for cz in range(12, IsleTileMapScript.HEIGHT - 6):
		for cx in range(6, IsleTileMapScript.WIDTH - 6):
			if tile_map.get_ground(cx, cz) == IsleTileMapScript.Ground.BEACH and _is_valid_bottle_spot(tile_map, cx, cz):
				beach_cells.append(Vector2i(cx, cz))
	if beach_cells.is_empty():
		# Lake District fallback: wash ashore along southern lakefront pebble/grass banks reachable on foot from plaza
		var reachable_vis := PackedByteArray()
		reachable_vis.resize(IsleTileMapScript.CELL_COUNT)
		reachable_vis.fill(0)
		var has_reach := false
		var seed_c := tile_map.get_plaza_origin() + Vector2i(2, 4)
		if tile_map.in_bounds(seed_c.x, seed_c.y) and tile_map.get_walkable_land(seed_c.x, seed_c.y):
			has_reach = true
			var q: Array[Vector2i] = [seed_c]
			reachable_vis[IsleTileMapScript.idx(seed_c.x, seed_c.y)] = 1
			var qi := 0
			while qi < q.size():
				var cur := q[qi]
				qi += 1
				var cur_h := tile_map.get_height(cur.x, cur.y)
				for d4 in DIRS_4:
					var nxt: Vector2i = cur + d4
					if not tile_map.in_bounds(nxt.x, nxt.y):
						continue
					var nci := IsleTileMapScript.idx(nxt.x, nxt.y)
					if int(reachable_vis[nci]) != 0:
						continue
					if tile_map.get_walkable_land(nxt.x, nxt.y) and absi(tile_map.get_height(nxt.x, nxt.y) - cur_h) <= 1:
						reachable_vis[nci] = 1
						q.append(nxt)
		var all_shore: Array[Vector2i] = []
		for cz in range(66, IsleTileMapScript.HEIGHT - 3):
			for cx in range(12, IsleTileMapScript.WIDTH - 12):
				var g := tile_map.get_ground(cx, cz)
				if g != IsleTileMapScript.Ground.ROCK_SHORE and g != IsleTileMapScript.Ground.GRASS:
					continue
				if tile_map.get_height(cx, cz) > 1 or not tile_map.get_walkable_land(cx, cz) or not _is_valid_bottle_spot(tile_map, cx, cz):
					continue
				var touches_lake := false
				for d4 in DIRS_4:
					var nbx := cx + d4.x
					var nbz := cz + d4.y
					if tile_map.in_bounds(nbx, nbz) and tile_map.get_ground(nbx, nbz) == IsleTileMapScript.Ground.SEA:
						touches_lake = true
						break
				if touches_lake:
					var cell_v := Vector2i(cx, cz)
					all_shore.append(cell_v)
					if not has_reach or int(reachable_vis[IsleTileMapScript.idx(cx, cz)]) != 0:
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
	var prev_pid := bottle_placement_id
	var removed_prev: Dictionary = {}
	if not prev_pid.is_empty() and tile_map.placements.has(prev_pid):
		removed_prev = tile_map.remove_placement(prev_pid)
	if not tile_map.add_placement({
		"id": pid,
		"kind": "message_bottle",
		"cx": spot.x,
		"cz": spot.y,
		"w": 1,
		"h": 1,
		"blocking": false,
		"recipe_id": rid,
	}):
		if not removed_prev.is_empty():
			tile_map.add_placement(removed_prev)
		return {"ok": false, "reason": "placement_failed"}
	bottle_day = day_key
	bottle_collected = false
	bottle_placement_id = pid
	bottle_recipe_id = rid
	return {"ok": true, "placement_id": pid, "cell": spot, "recipe_id": rid}


func pickup_bottle(pid: String, tile_map: IsleTileMapScript, pockets: IslePocketsScript) -> Dictionary:
	if tile_map == null or pockets == null:
		return {"ok": false, "reason": "not_found"}
	if tile_map.write_fence:
		return {"ok": false, "reason": "map_write_fenced"}
	if not tile_map.placements.has(pid):
		return {"ok": false, "reason": "not_found"}
	var p := tile_map.placements[pid] as Dictionary
	if String(p.get("kind", "")) != "message_bottle":
		return {"ok": false, "reason": "not_bottle"}
	var rid := String(p.get("recipe_id", bottle_recipe_id))
	var meta := {"recipe_id": rid}
	if not pockets.can_add("diy_recipe_card", 1, "", meta):
		return {"ok": false, "reason": "pocket_full"}
	var removed := tile_map.remove_placement(pid)
	if removed.is_empty():
		return {"ok": false, "reason": "map_write_fenced"}
	var added := pockets.add_item("diy_recipe_card", 1, -1, "", meta)
	if not bool(added.get("ok", false)):
		tile_map.add_placement(removed)
		return added
	if bottle_placement_id == pid:
		bottle_collected = true
		bottle_placement_id = ""
	return {"ok": true, "recipe_id": rid}


func open_present(slot_idx: int, pockets: IslePocketsScript, wallet: IsleWalletScript, diy: IsleDiyScript, db: IsleContentDBScript, world_seed: int, seasonal_events: Variant = null, clock: Variant = null) -> Dictionary:
	if pockets == null or db == null:
		return {"ok": false, "reason": "missing_dep"}
	var sd := pockets.get_slot(slot_idx)
	if sd.is_empty() or String(sd.get("id", "")) != "balloon_present":
		return {"ok": false, "reason": "not_present"}
	var raw_meta: Variant = sd.get("meta", {})
	var meta: Dictionary = (raw_meta as Dictionary) if raw_meta is Dictionary else {}
	var col := String(meta.get("color", "red"))
	var salt := int(meta.get("loot_seed", balloons_popped + 17))
	var rng := IsleRngScript.for_stream(world_seed, "present_open", salt)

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

	var rm_p := pockets.remove_slot(slot_idx, 1)
	if not bool(rm_p.get("ok", false)):
		return rm_p
	var a_res := pockets.add_item(reward_id, reward_qty, -1, "", reward_meta)
	if not bool(a_res.get("ok", false)):
		if reward_id.begins_with("bells_bag_") and wallet != null and wallet.can_credit_bells(int(db.get_item(reward_id).get("bells_value", 1000))):
			wallet.credit_bells(int(db.get_item(reward_id).get("bells_value", 1000)), true)
		else:
			pockets.add_item("balloon_present", 1, -1, String(sd.get("variant", "")), meta)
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
	var raw_bp: Variant = d.get("balloons_popped", 0)
	if raw_bp is int:
		balloons_popped = int(raw_bp)
	elif raw_bp is float and is_finite(float(raw_bp)) and float(raw_bp) == floor(float(raw_bp)):
		balloons_popped = int(raw_bp)
	else:
		_import_errors.append("invalid_balloons_popped")
		balloons_popped = 0
	if balloons_popped < 0:
		_import_errors.append("negative_balloons_popped")
		balloons_popped = 0


func validate_state() -> Array[String]:
	var errs: Array[String] = _import_errors.duplicate()
	if balloons_popped < 0:
		errs.append("negative_balloons_popped")
	return errs
