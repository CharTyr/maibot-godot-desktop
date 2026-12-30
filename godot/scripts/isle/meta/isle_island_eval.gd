extends RefCounted
class_name IsleIslandEval
## Ungraded Homestead Ecology & Progression State Container (`island_eval` schema v6-v8 compatible).
## Island 1-5 star grading has been retired so homestead building and landscaping stay unhurried and KPI-free.
## Retains:
## - `island_designer_unlocked` & `golden_can_diy_granted` persisted unlock flags
## - Natural cliff-edge `flower_lily_of_valley` blooming on thriving floral islands (every 7 forward days, cap 15)
## - Flower sprint-trample rules (`flower_lily_of_valley` strictly trample-immune)
## - Lossless v6-v8 save serialization & validation.

const IsleTileMapScript = preload("res://scripts/isle/world/isle_tile_map.gd")
const IsleRngScript = preload("res://scripts/isle/core/isle_rng.gd")

const WEED_FREE_LIMIT: int = 100
const CLUTTER_LIMIT: int = 15
const THRIVING_FLOWER_MIN: int = 90
const GOLDEN_CAN_FLOWER_MIN: int = 110
const MAX_LILY_OF_VALLEY_ON_ISLAND: int = 15
const LILY_SPAWN_INTERVAL_DAYS: int = 7

# Persisted state (schema-compatible with v6..v8 saves)
var bootstrapped: bool = false
var cached_stars: int = 1
var peak_stars: int = 1
var cached_dev_pts: int = 0
var cached_scenery_pts: int = 0
var golden_can_diy_granted: bool = false
var island_designer_unlocked: bool = false
var last_lily_spawn_day_key: int = -1

var last_report: Dictionary = {}
var _import_errors: Array[String] = []


func reset_fresh(_seed: int = 0) -> void:
	bootstrapped = false
	cached_stars = 1
	peak_stars = 1
	cached_dev_pts = 0
	cached_scenery_pts = 0
	golden_can_diy_granted = false
	island_designer_unlocked = false
	last_lily_spawn_day_key = -1
	last_report.clear()
	_import_errors.clear()


static func count_connected_inclines(tile_map: IsleTileMapScript) -> int:
	if tile_map == null or tile_map.ramps.is_empty():
		return 0
	var visited: Dictionary = {}
	var count := 0
	var dirs := [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
	for k in tile_map.ramps.keys():
		var ks := String(k)
		if visited.has(ks):
			continue
		var rd := tile_map.ramps[k] as Dictionary
		var r_dir := String(rd.get("dir", ""))
		var r_style := String(rd.get("style", ""))
		count += 1
		var parts := ks.split(",")
		if parts.size() < 2:
			visited[ks] = true
			continue
		var q: Array[Vector2i] = [Vector2i(int(parts[0]), int(parts[1]))]
		visited[ks] = true
		while not q.is_empty():
			var cur: Vector2i = q.pop_front()
			for d: Vector2i in dirs:
				var nc := cur + d
				var nk := "%d,%d" % [nc.x, nc.y]
				if visited.has(nk) or not tile_map.ramps.has(nk):
					continue
				var nrd := tile_map.ramps[nk] as Dictionary
				if String(nrd.get("dir", "")) == r_dir and String(nrd.get("style", "")) == r_style:
					visited[nk] = true
					q.append(nc)
	return count


static func is_clutter_placement(p: Dictionary) -> bool:
	var kind := String(p.get("kind", ""))
	if kind != "ground_item":
		return false
	var iid := String(p.get("item_id", ""))
	if iid == "tree_branch" and not bool(p.get("player_dropped", false)):
		return false
	return true


static func summarize_flora_ecology(tile_map: IsleTileMapScript) -> Dictionary:
	var flower_count := 0
	var bloomed_count := 0
	var weed_count := 0
	var clutter_count := 0
	var lily_count := 0
	if tile_map != null:
		for pv in tile_map.placements.values():
			if not (pv is Dictionary):
				continue
			var p := pv as Dictionary
			var kind := String(p.get("kind", ""))
			if kind == "flower":
				flower_count += 1
				var iid := String(p.get("item_id", ""))
				if iid == "flower_lily_of_valley":
					lily_count += 1
				var md: Dictionary = p.get("meta", {}) as Dictionary if p.get("meta") is Dictionary else {}
				if int(md.get("stage", 3)) >= 3:
					bloomed_count += 1
			elif kind == "weed":
				weed_count += 1
			elif is_clutter_placement(p):
				clutter_count += 1
	var tidy := (clutter_count <= CLUTTER_LIMIT) and (weed_count <= WEED_FREE_LIMIT)
	return {
		"flower_count": flower_count,
		"bloomed_count": bloomed_count,
		"lily_count": lily_count,
		"weed_count": weed_count,
		"clutter_count": clutter_count,
		"flora_thriving": tidy and bloomed_count >= THRIVING_FLOWER_MIN,
		"golden_can_ready": tidy and bloomed_count >= GOLDEN_CAN_FLOWER_MIN,
	}


func is_flora_thriving(tile_map: IsleTileMapScript) -> bool:
	if tile_map == null:
		return false
	var eco := summarize_flora_ecology(tile_map)
	return bool(eco.get("flora_thriving", false))


func is_golden_can_eligible(tile_map: IsleTileMapScript = null) -> bool:
	if tile_map == null:
		return false
	var eco := summarize_flora_ecology(tile_map)
	return bool(eco.get("golden_can_ready", false))


func grant_golden_can_if_eligible(tile_map: IsleTileMapScript, diy: Variant, nook_miles: Variant = null) -> Dictionary:
	if golden_can_diy_granted:
		return {"ok": true, "already_granted": true, "recipe_id": "diy_golden_watering_can"}
	if not is_golden_can_eligible(tile_map):
		return {"ok": false, "reason": "flora_not_ready"}
	if diy == null or not diy.has_method("learn_recipe"):
		return {"ok": false, "reason": "missing_diy"}
	var lr: Dictionary = diy.call("learn_recipe", "diy_golden_watering_can", nook_miles) as Dictionary
	if bool(lr.get("ok", false)) or String(lr.get("reason", "")) == "already_learned":
		golden_can_diy_granted = true
		return {"ok": true, "already_granted": false, "recipe_id": "diy_golden_watering_can"}
	return lr


func grant_five_star_golden_can_if_eligible(diy: Variant, nook_miles: Variant = null, tile_map: IsleTileMapScript = null) -> Dictionary:
	return grant_golden_can_if_eligible(tile_map, diy, nook_miles)


static func count_lilies_on_island(tile_map: IsleTileMapScript) -> int:
	if tile_map == null:
		return 0
	var n := 0
	for pv in tile_map.placements.values():
		if pv is Dictionary:
			var p := pv as Dictionary
			if String(p.get("kind", "")) == "flower" and String(p.get("item_id", "")) == "flower_lily_of_valley":
				n += 1
	return n


static func is_valid_cliff_edge_for_lily(tile_map: IsleTileMapScript, cx: int, cz: int, ramp_cell_set: Dictionary = {}) -> bool:
	if tile_map == null or not tile_map.in_bounds(cx, cz):
		return false
	if tile_map.is_boundary_ridge(cx, cz):
		return false
	var h := tile_map.get_height(cx, cz)
	if h < 2:
		return false
	if tile_map.get_ground(cx, cz) != IsleTileMapScript.Ground.GRASS:
		return false
	if tile_map.get_path(cx, cz) != IsleTileMapScript.PathKind.NONE:
		return false
	if not tile_map.get_any_placement_at(cx, cz).is_empty():
		return false
	if not ramp_cell_set.is_empty():
		if ramp_cell_set.has(cz * IsleTileMapScript.WIDTH + cx):
			return false
	elif not tile_map.ramps.is_empty() and not tile_map.get_ramp_at(cx, cz).is_empty():
		return false
	for d: Vector2i in [Vector2i(0, 1), Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, -1)]:
		var nx := cx + d.x
		var nz := cz + d.y
		if tile_map.in_bounds(nx, nz) and tile_map.get_height(nx, nz) < h:
			return true
	return false


func try_spawn_weekly_lily(tile_map: IsleTileMapScript, world_seed: int, cur_dk: int, hw_dk: int) -> Dictionary:
	## Spawns at most 1 cliff-edge `flower_lily_of_valley` per 7 forward days when island flora thrives (cap 15, rollback-immune!).
	if tile_map == null or cur_dk < hw_dk:
		return {"ok": true, "spawned": false}
	if last_lily_spawn_day_key >= 0 and (cur_dk - last_lily_spawn_day_key) < LILY_SPAWN_INTERVAL_DAYS:
		return {"ok": true, "spawned": false, "reason": "cooldown"}
	var eco := summarize_flora_ecology(tile_map)
	if not bool(eco.get("flora_thriving", false)):
		return {"ok": true, "spawned": false}
	if int(eco.get("lily_count", 0)) >= MAX_LILY_OF_VALLEY_ON_ISLAND:
		return {"ok": true, "spawned": false, "reason": "cap_reached"}
	if int(eco.get("flower_count", 0)) >= 300:
		return {"ok": true, "spawned": false, "reason": "flower_cap_reached"}

	var ramp_cells: Dictionary = {}
	for rv in tile_map.ramps.values():
		if rv is Dictionary:
			var rd := rv as Dictionary
			ramp_cells[int(rd.get("cz", -1)) * IsleTileMapScript.WIDTH + int(rd.get("cx", -1))] = true

	var south_edge: Array[Vector2i] = []
	var any_edge: Array[Vector2i] = []
	for cz in range(4, IsleTileMapScript.HEIGHT - 4):
		for cx in range(4, IsleTileMapScript.WIDTH - 4):
			if is_valid_cliff_edge_for_lily(tile_map, cx, cz, ramp_cells):
				var h := tile_map.get_height(cx, cz)
				if tile_map.in_bounds(cx, cz + 1) and tile_map.get_height(cx, cz + 1) < h:
					south_edge.append(Vector2i(cx, cz))
				else:
					any_edge.append(Vector2i(cx, cz))
	var pool := south_edge if not south_edge.is_empty() else any_edge
	if pool.is_empty():
		return {"ok": true, "spawned": false}

	var rng := IsleRngScript.for_stream(world_seed, "m6_lily_spawn", cur_dk)
	var c := pool[rng.randi_range(0, pool.size() - 1)]
	var pid := "lily_%d_%d_%d" % [cur_dk, c.x, c.y]
	var added := tile_map.add_placement({
		"id": pid,
		"kind": "flower",
		"item_id": "flower_lily_of_valley",
		"cx": c.x,
		"cz": c.y,
		"w": 1,
		"h": 1,
		"blocking": false,
		"meta": {"stage": 3, "sterile": true, "trample_immune": true},
	})
	if not added:
		return {"ok": true, "spawned": false}
	last_lily_spawn_day_key = cur_dk
	return {
		"ok": true,
		"spawned": true,
		"pid": pid,
		"cell": c,
		"acre": IsleTileMapScript.cell_to_acre(c.x, c.y),
	}


static func can_trample_flower_at(tile_map: IsleTileMapScript, cx: int, cz: int) -> bool:
	if tile_map == null:
		return false
	var gp := tile_map.get_ground_placement_at(cx, cz)
	if gp.is_empty() or String(gp.get("kind", "")) != "flower":
		return false
	var iid := String(gp.get("item_id", ""))
	var md: Dictionary = gp.get("meta", {}) as Dictionary if (gp.get("meta") is Dictionary) else {}
	if iid == "flower_lily_of_valley" or bool(md.get("trample_immune", false)):
		return false
	return int(md.get("stage", 3)) >= 3


static func try_trample_flower_at(tile_map: IsleTileMapScript, cx: int, cz: int, is_sprinting: bool) -> Dictionary:
	## Sprinting through ordinary bloomed flowers regresses stage 3 -> 2; `flower_lily_of_valley` is STRICTLY trample-immune!
	if not is_sprinting or tile_map == null:
		return {"ok": true, "trampled": false}
	var gp := tile_map.get_ground_placement_at(cx, cz)
	if gp.is_empty() or String(gp.get("kind", "")) != "flower":
		return {"ok": true, "trampled": false}
	var iid := String(gp.get("item_id", ""))
	var md: Dictionary = (gp.get("meta", {}) as Dictionary).duplicate(true) if (gp.get("meta") is Dictionary) else {}
	if iid == "flower_lily_of_valley" or bool(md.get("trample_immune", false)):
		return {"ok": true, "trampled": false, "immune": true}
	var stg := int(md.get("stage", 3))
	if stg >= 3:
		md["stage"] = 2
		var upd := gp.duplicate(true)
		upd["meta"] = md
		if not tile_map.update_placement(String(gp.get("id", "")), upd):
			return {"ok": false, "trampled": false, "reason": "map_write_fenced"}
		return {"ok": true, "trampled": true, "new_stage": 2}
	return {"ok": true, "trampled": false}


func validate_state() -> Array[String]:
	var errs: Array[String] = _import_errors.duplicate()
	if cached_stars < 1 or cached_stars > 5:
		errs.append("invalid_cached_stars_%d" % cached_stars)
	if peak_stars < 1 or peak_stars > 5 or peak_stars < cached_stars:
		errs.append("invalid_peak_stars_%d" % peak_stars)
	if cached_dev_pts < 0 or cached_scenery_pts < 0:
		errs.append("negative_eval_pts")
	if last_lily_spawn_day_key < -1:
		errs.append("invalid_last_lily_spawn_day_key")
	return errs


func to_dict() -> Dictionary:
	return {
		"bootstrapped": bootstrapped,
		"cached_stars": cached_stars,
		"peak_stars": peak_stars,
		"cached_dev_pts": cached_dev_pts,
		"cached_scenery_pts": cached_scenery_pts,
		"golden_can_diy_granted": golden_can_diy_granted,
		"island_designer_unlocked": island_designer_unlocked,
		"last_lily_spawn_day_key": last_lily_spawn_day_key,
	}


func _read_strict_bool(d: Dictionary, key: String, default_val: bool) -> bool:
	if not d.has(key):
		return default_val
	var raw: Variant = d[key]
	if raw is bool:
		return bool(raw)
	_import_errors.append("invalid_bool_%s" % key)
	return default_val


func _read_strict_int(d: Dictionary, key: String, default_val: int) -> int:
	if not d.has(key):
		return default_val
	var raw: Variant = d[key]
	if raw is int:
		return int(raw)
	if raw is float:
		var fv := float(raw)
		if is_nan(fv) or is_inf(fv) or fv != floor(fv):
			_import_errors.append("non_integer_%s" % key)
			return default_val
		return int(fv)
	_import_errors.append("invalid_type_%s" % key)
	return default_val


func from_dict(d: Dictionary) -> void:
	reset_fresh(0)
	if d.is_empty():
		return
	bootstrapped = _read_strict_bool(d, "bootstrapped", false)
	cached_stars = _read_strict_int(d, "cached_stars", 1)
	peak_stars = _read_strict_int(d, "peak_stars", cached_stars)
	cached_dev_pts = _read_strict_int(d, "cached_dev_pts", 0)
	cached_scenery_pts = _read_strict_int(d, "cached_scenery_pts", 0)
	golden_can_diy_granted = _read_strict_bool(d, "golden_can_diy_granted", false)
	island_designer_unlocked = _read_strict_bool(d, "island_designer_unlocked", false)
	last_lily_spawn_day_key = _read_strict_int(d, "last_lily_spawn_day_key", -1)
