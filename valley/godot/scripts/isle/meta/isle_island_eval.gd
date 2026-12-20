extends RefCounted
class_name IsleIslandEval
## 1-5 Star Island Evaluation Engine (Pure Integer Centi-Points: 1 pt = 100 cp).
## - Dual-axis Development + Scenery scoring with 14x12 (8x8 tile) block uniqueness & congestion grid.
## - 4-neighbor connected-component incline counting (never double-counts 2-cell-wide ramps!).
## - Strict clutter (>15, exempting natural tree branches/shells/star shards), overgrown trees (>220),
##   congestion (>=45/64), and weed (>100, capped -30 pts) rules.
## - Deterministic Secretary Kui (secretary_kui) single-bottleneck advice ladder.
## - 5-Star rewards: unlocks `diy_golden_watering_can` (tool_golden_watering_can, durability_max == 0)
##   and spawns cliff-edge `flower_lily_of_valley` (elevation >= 2, max 1 per 7 forward days, cap 15, trample-immune!).

const IsleTileMapScript = preload("res://scripts/isle/world/isle_tile_map.gd")
const IsleTreesScript = preload("res://scripts/isle/activities/isle_trees.gd")
const IsleContentDBScript = preload("res://scripts/isle/core/isle_content_db.gd")
const IsleRngScript = preload("res://scripts/isle/core/isle_rng.gd")

const BLOCK_COLS: int = 14 # 112 / 8
const BLOCK_ROWS: int = 12 # 96 / 8
const BLOCK_COUNT: int = 168

const TREE_SCENERY_CAP_CP: int = 19000 # 190 pts
const OVERGROWN_TREES_LIMIT: int = 220
const WEED_FREE_LIMIT: int = 100
const WEED_DEDUCT_CAP_CP: int = 3000 # -30 pts
const CLUTTER_LIMIT: int = 15
const CONGESTION_TILE_LIMIT: int = 45
const MAX_LILY_OF_VALLEY_ON_ISLAND: int = 15
const LILY_SPAWN_INTERVAL_DAYS: int = 7

# Thresholds indexed by star 1..5
const DEV_REQ := {1: 0, 2: 80, 3: 160, 4: 400, 5: 665}
const SCN_REQ := {1: 0, 2: 200, 3: 270, 4: 350, 5: 450}
const VIL_REQ := {1: 0, 2: 0, 3: 7, 4: 7, 5: 8}

# Persisted state
var bootstrapped: bool = false
var cached_stars: int = 1
var peak_stars: int = 1
var cached_dev_pts: int = 0
var cached_scenery_pts: int = 0
var golden_can_diy_granted: bool = false
var island_designer_unlocked: bool = false
var last_lily_spawn_day_key: int = -1

# Transient detailed breakdown from last recompute()
var last_report: Dictionary = {}
var _import_errors: Array[String] = []


func reset_fresh() -> void:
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
	## Counts distinct 4-neighbor connected components of `tile_map.ramps` sharing (dir, style).
	## Each 2-tile-wide incline occupies 2 cells -> counts strictly as 1 incline (+15 pts)!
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
	# Naturally fallen tree branches (not player-dropped) are exempt so fresh morning islands aren't penalized!
	if iid == "tree_branch" and not bool(p.get("player_dropped", false)):
		return false
	return true


static func _is_craftable_diy(iid: String, db: IsleContentDBScript) -> bool:
	if db == null or iid.is_empty():
		return false
	if db.item_has_tag(iid, "diy") or db.item_has_tag(iid, "ugc"):
		return true
	for r_v in db.recipes:
		if r_v is Dictionary and String((r_v as Dictionary).get("output", "")) == iid:
			return true
	return false


func compute_report(
	tile_map: IsleTileMapScript,
	db: IsleContentDBScript,
	villagers: Variant = null,
	town_hall: Variant = null,
	_construction: Variant = null
) -> Dictionary:
	## Pure read-only evaluation (ZERO state mutation! Safe for UI preview & inspection).
	var dev_cp: int = 0
	var scenery_cp: int = 0

	var facility_count: int = 0
	var bridge_count: int = tile_map.bridges.size() if tile_map != null else 0
	var incline_count: int = count_connected_inclines(tile_map)
	var fence_count: int = 0
	var furniture_count: int = 0
	var diy_outdoor_count: int = 0
	var adult_tree_count: int = 0
	var sapling_count: int = 0
	var flower_count: int = 0
	var weed_count: int = 0
	var clutter_count: int = 0
	var raw_tree_cp: int = 0

	# Facilities (+1500 cp each; Shop T2 counts +3000 cp for base store + T2 expansion)
	if town_hall != null and int(town_hall.get("stage")) >= 1:
		dev_cp += 1500
		facility_count += 1
	dev_cp += (bridge_count + incline_count) * 1500

	var block_furn_count: PackedInt32Array = PackedInt32Array()
	block_furn_count.resize(BLOCK_COUNT)
	block_furn_count.fill(0)
	var block_unique_sets: Array[Dictionary] = []
	block_unique_sets.resize(BLOCK_COUNT)
	for bi in range(BLOCK_COUNT):
		block_unique_sets[bi] = {}
	var block_blocking_tiles: PackedInt32Array = PackedInt32Array()
	block_blocking_tiles.resize(BLOCK_COUNT)
	block_blocking_tiles.fill(0)

	if tile_map != null:
		for pv in tile_map.placements.values():
			if not (pv is Dictionary):
				continue
			var p := pv as Dictionary
			var kind := String(p.get("kind", ""))
			var iid := String(p.get("item_id", p.get("def_id", "")))
			var cx := int(p.get("cx", 0))
			var cz := int(p.get("cz", 0))
			var w := maxi(1, int(p.get("w", 1)))
			var h := maxi(1, int(p.get("h", 1)))
			var bx := clampi(cx >> 3, 0, BLOCK_COLS - 1)
			var bz := clampi(cz >> 3, 0, BLOCK_ROWS - 1)
			var bidx := bz * BLOCK_COLS + bx

			if kind == "ground_item":
				if is_clutter_placement(p):
					clutter_count += 1
			elif kind == "shop_t1":
				dev_cp += 1500
				facility_count += 1
			elif kind == "shop_t2":
				dev_cp += 3000
				facility_count += 1
			elif kind == "tailor_shop" or kind == "campsite" or kind == "museum_building":
				dev_cp += 1500
				facility_count += 1
			elif kind == "fence" or (kind == "furniture" and db != null and not iid.is_empty() and db.get_item_category(iid) == "fence"):
				fence_count += 1
				dev_cp += 20
				if _is_craftable_diy(iid, db):
					scenery_cp += 25
					diy_outdoor_count += 1
				if bool(p.get("blocking", true)):
					for dz_f in range(h):
						for dx_f in range(w):
							var bx2 := clampi((cx + dx_f) >> 3, 0, BLOCK_COLS - 1)
							var bz2 := clampi((cz + dz_f) >> 3, 0, BLOCK_ROWS - 1)
							block_blocking_tiles[bz2 * BLOCK_COLS + bx2] += 1
			elif kind == "furniture":
				furniture_count += 1
				var is_ugc := db != null and db.item_has_tag(iid, "ugc")
				var base_item_cp := 150 if is_ugc else 100
				var idef := db.get_item(iid) if db != null else {}
				var buy_p := int(idef.get("buy_price", 0))
				var sell_p := int(idef.get("sell_price", 0))
				var val := maxi(buy_p, sell_p * 4)
				if val >= 2000:
					base_item_cp += 100
				if val >= 20000:
					base_item_cp += 100
				var suitable := (w * h >= 2)
				if not suitable and db != null:
					for t_tag in ["outdoor", "light", "workbench", "cooking", "nautical", "seat", "table"]:
						if db.item_has_tag(iid, t_tag):
							suitable = true
							break
				if suitable:
					base_item_cp += 50
				dev_cp += base_item_cp
				block_furn_count[bidx] += 1
				if not iid.is_empty():
					block_unique_sets[bidx][iid] = true
				if _is_craftable_diy(iid, db):
					scenery_cp += 75
					diy_outdoor_count += 1
				if bool(p.get("blocking", true)):
					for dz_b in range(h):
						for dx_b in range(w):
							var bx3 := clampi((cx + dx_b) >> 3, 0, BLOCK_COLS - 1)
							var bz3 := clampi((cz + dz_b) >> 3, 0, BLOCK_ROWS - 1)
							block_blocking_tiles[bz3 * BLOCK_COLS + bx3] += 1
			elif IsleTreesScript.is_tree_kind(kind) or kind == "money_tree":
				adult_tree_count += 1
				raw_tree_cp += 100
			elif kind in ["sapling", "money_sapling"]:
				sapling_count += 1
				raw_tree_cp += 50
			elif kind == "flower":
				flower_count += 1
				var meta_d: Dictionary = p.get("meta", {}) as Dictionary if (p.get("meta") is Dictionary) else {}
				var stg := int(meta_d.get("stage", 3))
				if stg >= 3:
					scenery_cp += 100
				elif stg == 2:
					scenery_cp += 70
				else:
					scenery_cp += 50
			elif kind == "weed":
				weed_count += 1
			elif is_clutter_placement(p):
				clutter_count += 1

	# Per-block uniqueness bonus + max congestion scan
	var max_block_blocking := 0
	var block_variety_cp := 0
	for bi in range(BLOCK_COUNT):
		var nb := block_furn_count[bi]
		var ub := block_unique_sets[bi].size()
		if nb >= 10:
			block_variety_cp += ub * 75
		elif nb >= 5:
			block_variety_cp += ub * 50
		elif nb >= 1:
			block_variety_cp += ub * 25
		if block_blocking_tiles[bi] > max_block_blocking:
			max_block_blocking = block_blocking_tiles[bi]
	dev_cp += block_variety_cp

	# Tree scenery cap (190 pts) & weed deduction (>100 weeds, capped -30 pts)
	scenery_cp += mini(raw_tree_cp, TREE_SCENERY_CAP_CP)
	var penalty_weeds := weed_count > WEED_FREE_LIMIT
	if penalty_weeds:
		scenery_cp -= mini((weed_count - WEED_FREE_LIMIT) * 100, WEED_DEDUCT_CAP_CP)

	var dev_pts := int(dev_cp / 100)
	var scenery_pts := maxi(0, int(scenery_cp / 100))
	var villager_count := int(villagers.call("get_villager_count")) if (villagers != null and villagers.has_method("get_villager_count")) else 0

	var penalty_clutter := clutter_count > CLUTTER_LIMIT
	var penalty_overgrown_trees := adult_tree_count > OVERGROWN_TREES_LIMIT
	var penalty_congestion := max_block_blocking >= CONGESTION_TILE_LIMIT

	var raw_stars := 1
	if villager_count >= 8 and dev_pts >= int(DEV_REQ[5]) and scenery_pts >= int(SCN_REQ[5]):
		raw_stars = 5
	elif villager_count >= 7 and dev_pts >= int(DEV_REQ[4]) and scenery_pts >= int(SCN_REQ[4]):
		raw_stars = 4
	elif villager_count >= 7 and dev_pts >= int(DEV_REQ[3]) and scenery_pts >= int(SCN_REQ[3]):
		raw_stars = 3
	elif dev_pts >= int(DEV_REQ[2]) and scenery_pts >= int(SCN_REQ[2]):
		raw_stars = 2

	var has_blocking_penalty := penalty_clutter or penalty_overgrown_trees or penalty_congestion
	var stars := mini(raw_stars, 4) if has_blocking_penalty else raw_stars
	var eff_peak := maxi(peak_stars, stars)

	var report := {
		"stars": stars,
		"raw_stars": raw_stars,
		"peak_stars": eff_peak,
		"dev_pts": dev_pts,
		"scenery_pts": scenery_pts,
		"dev_cp": dev_cp,
		"scenery_cp": scenery_cp,
		"villager_count": villager_count,
		"facility_count": facility_count,
		"bridge_count": bridge_count,
		"incline_count": incline_count,
		"fence_count": fence_count,
		"furniture_count": furniture_count,
		"diy_outdoor_count": diy_outdoor_count,
		"adult_tree_count": adult_tree_count,
		"sapling_count": sapling_count,
		"flower_count": flower_count,
		"weed_count": weed_count,
		"clutter_count": clutter_count,
		"max_block_blocking_tiles": max_block_blocking,
		"penalty_clutter": penalty_clutter,
		"penalty_overgrown_trees": penalty_overgrown_trees,
		"penalty_congestion": penalty_congestion,
		"penalty_weeds": penalty_weeds,
		"golden_can_diy_granted": golden_can_diy_granted,
		"island_designer_unlocked": island_designer_unlocked,
	}
	report["advice"] = build_kui_evaluation_report(report)
	report["star_title"] = get_star_title(stars)
	return report


func recompute(
	tile_map: IsleTileMapScript,
	db: IsleContentDBScript,
	villagers: Variant = null,
	town_hall: Variant = null,
	construction: Variant = null
) -> Dictionary:
	var report := compute_report(tile_map, db, villagers, town_hall, construction)
	cached_stars = int(report["stars"])
	if cached_stars > peak_stars:
		peak_stars = cached_stars
	cached_dev_pts = int(report["dev_pts"])
	cached_scenery_pts = int(report["scenery_pts"])
	last_report = report
	return report


static func get_star_title(stars: int) -> String:
	match clampi(stars, 1, 5):
		5: return "五星梦幻度假胜地"
		4: return "四星宜居海风名岛"
		3: return "三星活力乐声小岛"
		2: return "二星初见规模海岛"
		_: return "一星原野拓荒海岛"


static func build_kui_evaluation_report(ev: Dictionary) -> String:
	## Deterministic priority ladder returning the exact single bottleneck blocking next star!
	var stars := int(ev.get("stars", 1))
	var dev_pts := int(ev.get("dev_pts", 0))
	var scn_pts := int(ev.get("scenery_pts", 0))
	var vil_n := int(ev.get("villager_count", 0))
	var clutter_n := int(ev.get("clutter_count", 0))
	var tree_n := int(ev.get("adult_tree_count", 0))
	var weed_n := int(ev.get("weed_count", 0))
	var fac_n := int(ev.get("facility_count", 0)) + int(ev.get("bridge_count", 0)) + int(ev.get("incline_count", 0))
	var fence_n := int(ev.get("fence_count", 0))

	if bool(ev.get("penalty_clutter", false)):
		return "岛民们反映地上散落了太多东西（当前 %d 件，需清理至 15 件以内），先把地面收拾干净吧！" % clutter_n
	if bool(ev.get("penalty_overgrown_trees", false)):
		return "岛上的树木过于茂密，大家散步时都快迷路啦（当前 %d 棵，建议修剪至 220 棵以内）！" % tree_n
	if bool(ev.get("penalty_congestion", false)):
		return "局部街区的家具摆得太拥挤挡路了，试着把摆设分散到其他区域吧！"
	if bool(ev.get("penalty_weeds", false)):
		return "岛上的杂草有些疯长了（当前 %d 株，建议拔除至 100 株以内），大家一起除除草吧！" % weed_n
	if stars < 3 and vil_n < 7:
		return "想要迈向 3 星海岛并邀请弦音登台，我们还需要邀请更多伙伴移居（当前 %d/7 位常驻居民）！" % vil_n
	if stars == 4 and vil_n < 8:
		return "想要迈向 5 星海岛，还需要邀请更多伙伴移居MaiValley（当前 %d/8 位常驻居民）！" % vil_n
	if stars >= 5:
		return "太了不起啦！MaiValley已经获得满星 5 星评价，悬崖边将悄然绽放稀有铃兰，金色浇水壶配方也已奉上！"

	var next_s := mini(5, stars + 1)
	var need_dev := maxi(0, int(DEV_REQ[next_s]) - dev_pts)
	var need_scn := maxi(0, int(SCN_REQ[next_s]) - scn_pts)
	if need_dev >= need_scn and need_dev > 0:
		if fac_n < 4:
			return "多修建桥梁坡道或完善商店与衣坊设施，目前迈向 %d 星发展度还差 %d 分！" % [next_s, need_dev]
		if fence_n < 20:
			return "在庭院周围添置一些栅栏并分散摆放户外家具，发展度还差 %d 分！" % need_dev
		return "在户外不同区块多摆放种类丰富的家具，目前迈向 %d 星发展度还差 %d 分！" % [next_s, need_dev]
	if tree_n < 120:
		return "多栽种些果树与针阔叶树增添绿意，目前迈向 %d 星自然景致还差 %d 分！" % [next_s, need_scn]
	return "多培育盛开的花朵或摆放工作台 DIY 装饰，目前迈向 %d 星自然景致还差 %d 分！" % [next_s, need_scn]


func grant_five_star_golden_can_if_eligible(diy: Variant, nook_miles: Variant = null) -> Dictionary:
	## Grants canonical zero-durability `diy_golden_watering_can` -> `tool_golden_watering_can` strictly ONCE while at 5★!
	if cached_stars < 5:
		return {"ok": false, "reason": "need_five_stars"}
	if golden_can_diy_granted:
		return {"ok": true, "already_granted": true, "recipe_id": "diy_golden_watering_can"}
	if diy == null or not diy.has_method("learn_recipe"):
		return {"ok": false, "reason": "missing_diy"}
	var lr: Dictionary = diy.call("learn_recipe", "diy_golden_watering_can", nook_miles) as Dictionary
	if bool(lr.get("ok", false)) or String(lr.get("reason", "")) == "already_learned":
		golden_can_diy_granted = true
		return {"ok": true, "already_granted": false, "recipe_id": "diy_golden_watering_can"}
	return lr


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


static func is_valid_cliff_edge_for_lily(tile_map: IsleTileMapScript, cx: int, cz: int) -> bool:
	if tile_map == null or not tile_map.in_bounds(cx, cz):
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
	if not tile_map.get_ramp_at(cx, cz).is_empty():
		return false
	# Must sit strictly on a cliff edge (at least 1 cardinal neighbor strictly lower; prefer southern drop!)
	for d: Vector2i in [Vector2i(0, 1), Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, -1)]:
		var nx := cx + d.x
		var nz := cz + d.y
		if tile_map.in_bounds(nx, nz) and tile_map.get_height(nx, nz) < h:
			return true
	return false


func try_spawn_weekly_lily(tile_map: IsleTileMapScript, world_seed: int, cur_dk: int, hw_dk: int) -> Dictionary:
	## Spawns at most 1 cliff-edge `flower_lily_of_valley` per 7 forward days while island is 5★ (cap 15, rollback-immune!).
	if tile_map == null or cached_stars < 5 or cur_dk < hw_dk:
		return {"ok": true, "spawned": false}
	if last_lily_spawn_day_key >= 0 and (cur_dk - last_lily_spawn_day_key) < LILY_SPAWN_INTERVAL_DAYS:
		return {"ok": true, "spawned": false, "reason": "cooldown"}
	if count_lilies_on_island(tile_map) >= MAX_LILY_OF_VALLEY_ON_ISLAND:
		return {"ok": true, "spawned": false, "reason": "cap_reached"}
	var total_fl := 0
	for pv in tile_map.placements.values():
		if pv is Dictionary and String((pv as Dictionary).get("kind", "")) == "flower":
			total_fl += 1
	if total_fl >= 300:
		return {"ok": true, "spawned": false, "reason": "flower_cap_reached"}

	var south_edge: Array[Vector2i] = []
	var any_edge: Array[Vector2i] = []
	for cz in range(4, IsleTileMapScript.HEIGHT - 4):
		for cx in range(4, IsleTileMapScript.WIDTH - 4):
			if is_valid_cliff_edge_for_lily(tile_map, cx, cz):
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
	reset_fresh()
	if d.is_empty():
		return
	bootstrapped = bool(d.get("bootstrapped", false))
	cached_stars = _read_strict_int(d, "cached_stars", 1)
	peak_stars = _read_strict_int(d, "peak_stars", cached_stars)
	cached_dev_pts = _read_strict_int(d, "cached_dev_pts", 0)
	cached_scenery_pts = _read_strict_int(d, "cached_scenery_pts", 0)
	golden_can_diy_granted = bool(d.get("golden_can_diy_granted", false))
	island_designer_unlocked = bool(d.get("island_designer_unlocked", false))
	last_lily_spawn_day_key = _read_strict_int(d, "last_lily_spawn_day_key", -1)
