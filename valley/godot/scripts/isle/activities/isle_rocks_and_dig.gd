extends RefCounted
class_name IsleRocksAndDig
## Complete Ground, Rock, Money Tree, Chopping & Traversal Activity Engine:
##   - 6 Island Rocks: 10-second 8-hit timed combo, daily Money Rock exact 16,100 Bells
##     (100, 200, 400, 800, 1000, 2000, 4000, 8000), fruit-stamina rock smash + 1/day respawn
##   - Daily Glowing Spot: dig 1,000 Bells -> bury Bells bag -> Money Tree (<=10k 100% 3x; >10k 30% 3x / 70% 3x10k)
##   - Beach Manila Clam water-spurts
##   - Dig/Fill holes, dig up stumps/trees (w/ fruit stamina), 3-hit Wood Chopping (stone axe preserves / iron axe fells)
##   - Vaulting Pole river jump & Ladder cliff climb!

const IsleTileMapScript = preload("res://scripts/isle/world/isle_tile_map.gd")
const IsleWorldPropsScript = preload("res://scripts/isle/world/isle_world_props.gd")
const IslePocketsScript = preload("res://scripts/isle/player/isle_pockets.gd")
const IsleWalletScript = preload("res://scripts/isle/player/isle_wallet.gd")
const IsleStaminaScript = preload("res://scripts/isle/player/isle_stamina.gd")
const IsleTreesScript = preload("res://scripts/isle/activities/isle_trees.gd")
const IsleToolRingScript = preload("res://scripts/isle/player/isle_tool_ring.gd")
const IsleContentDBScript = preload("res://scripts/isle/core/isle_content_db.gd")
const IsleNookMilesScript = preload("res://scripts/isle/meta/isle_nook_miles.gd")
const IsleRngScript = preload("res://scripts/isle/core/isle_rng.gd")

const TARGET_ROCKS: int = 6
const DAILY_CLAMS: int = 4
const STUMP_REGROW_DAYS: int = 3
const ROCK_COMBO_WINDOW_MS: int = 10000
const PLAYER_CLICK_COMBO_GRACE_MS: int = 5000
const MONEY_ROCK_SEQ: Array[int] = [100, 200, 300, 500, 1000, 2000, 4000, 8000]

var daily_day_key: int = -1
var money_rock_id: String = ""
var rock_hits_today: Dictionary = {} # rock_pid -> int (0..8)
var rock_combo_start_ms: Dictionary = {} # rock_pid -> int ms (transient runtime window)
var rock_combo_start_unix: Dictionary = {} # rock_pid -> int unix sec (persisted across reload/rollback)
var tree_chops_today: Dictionary = {} # tree_pid -> int (0..3)
var glow_spot_day: int = -1
var _mrock_seq: int = 0
var _sapling_seq: int = 0
var cleared_ambient_flora: Dictionary = {} # int(cx + cz * WIDTH) -> true
var ambient_flora_revision: int = 0


func reset_fresh(_seed: int = 0) -> void:
	daily_day_key = -1
	money_rock_id = ""
	rock_hits_today.clear()
	rock_combo_start_ms.clear()
	rock_combo_start_unix.clear()
	tree_chops_today.clear()
	glow_spot_day = -1
	_mrock_seq = 0
	_sapling_seq = 0
	cleared_ambient_flora.clear()
	ambient_flora_revision = 0


func on_day_rollover(tile_map: IsleTileMapScript, world_seed: int, day_key: int, checkin_clearings: Dictionary = {}) -> Dictionary:
	var summary := {"rocks_respawned": 0, "clams_added": 0, "glow_spawned": false, "money_trees_grown": 0, "trees_regrown": 0}
	if tile_map == null or tile_map.write_fence:
		return summary
	daily_day_key = day_key
	rock_hits_today.clear()
	rock_combo_start_ms.clear()
	rock_combo_start_unix.clear()
	tree_chops_today.clear()

	# 1. Single read-only scan collecting saplings, regrowing stumps, rocks, stale glow spots, and clam count
	var growing: Array[Dictionary] = []
	var to_grow_saplings: Array[String] = []
	var to_mature: Array[String] = []
	var to_regrow_stumps: Array[String] = []
	var rock_ids: Array[String] = []
	var old_glows: Array[String] = []
	var cur_clams := 0
	for pid_k in tile_map.placements.keys():
		var p_ro := tile_map.placements[pid_k] as Dictionary
		var pk := String(p_ro.get("kind", ""))
		var pid_s := String(pid_k)
		if pk == "shrub" or IsleTreesScript.is_tree_kind(pk):
			var stage := int(p_ro.get("growth_stage", 4))
			if stage < 4 and not p_ro.get("meta", {}).get("growth_locked", false):
				if pk == "shrub" or stage < 3 or not near_large_tree(tile_map, Vector2i(p_ro.cx, p_ro.cz)):
					var grown := p_ro.duplicate(true)
					grown.growth_stage = stage + 1
					if stage == 3 and IsleTreesScript.is_fruit_tree(grown):
						grown.fruit_count = 3
					growing.append(grown)
		elif pk == "money_tree_sapling":
			var age := int(p_ro.get("age_days", 0)) + 1
			if age >= 3:
				to_mature.append(pid_s)
			else:
				to_grow_saplings.append(pid_s)
		elif pk == "stump" and bool(p_ro.get("stump_regrows", false)):
			var reg_day := int(p_ro.get("stump_regrow_day", 0))
			if reg_day > 0 and day_key >= reg_day:
				to_regrow_stumps.append(pid_s)
		elif pk == "rock":
			rock_ids.append(pid_s)
		elif pk == "glow_spot" or pk == "glow_hole":
			old_glows.append(pid_s)
		elif pk == "clam_spurt":
			cur_clams += 1
	for grown in growing:
		tile_map.update_placement(grown.id, grown)
	for gpid in to_grow_saplings:
		if not tile_map.placements.has(gpid):
			continue
		var gp_s := (tile_map.placements[gpid] as Dictionary).duplicate(true)
		gp_s["age_days"] = int(gp_s.get("age_days", 0)) + 1
		tile_map.update_placement(gpid, gp_s)
	for mpid in to_mature:
		if not tile_map.placements.has(mpid):
			continue
		var sp := (tile_map.placements[mpid] as Dictionary).duplicate(true)
		sp["age_days"] = int(sp.get("age_days", 0)) + 1
		sp["kind"] = "money_tree"
		sp["blocking"] = true
		sp["bags_left"] = 3
		var rm_m := tile_map.remove_placement(mpid)
		if not rm_m.is_empty():
			if tile_map.add_placement(sp):
				summary["money_trees_grown"] = int(summary["money_trees_grown"]) + 1
			else:
				tile_map.add_placement(rm_m)
	# 1b. Regrow felled trees whose stumps were NOT chopped/dug out!
	for spid in to_regrow_stumps:
		if not tile_map.placements.has(spid):
			continue
		var stp := (tile_map.placements[spid] as Dictionary).duplicate(true)
		var orig_k := String(stp.get("stump_origin_kind", "hardwood_tree"))
		if not IsleTreesScript.is_tree_kind(orig_k):
			orig_k = "hardwood_tree"
		stp["kind"] = orig_k
		stp["blocking"] = true
		var orig_sub := String(stp.get("stump_origin_subtype", ""))
		if not orig_sub.is_empty():
			stp["subtype"] = orig_sub
		var orig_fr := String(stp.get("stump_origin_fruit_id", ""))
		if not orig_fr.is_empty():
			stp["fruit_id"] = orig_fr
		if IsleTreesScript.is_fruit_tree(stp):
			stp["fruit_count"] = 3
			stp["fruit_regrow_day"] = 0
		stp.erase("stump_origin_kind")
		stp.erase("stump_origin_subtype")
		stp.erase("stump_origin_fruit_id")
		stp.erase("stump_felled_day")
		stp.erase("stump_regrow_day")
		stp.erase("stump_regrows")
		stp.erase("mossy")
		if tile_map.update_placement(spid, stp):
			summary["trees_regrown"] = int(summary["trees_regrown"]) + 1

	# 2. Respawn at most 1 smashed rock per day up to TARGET_ROCKS (6)
	if rock_ids.size() < TARGET_ROCKS:
		var spot := _find_clear_grass_spot(tile_map, world_seed, day_key, "rock_respawn", true, checkin_clearings)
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

	# 4. Daily Glowing Spot (replace stale un-dug glow spot from previous day; avoid ID collision w/ matured trees!)
	for og in old_glows:
		tile_map.remove_placement(og)
	var gspot := _find_clear_grass_spot(tile_map, world_seed, day_key, "glow_spot", false, checkin_clearings)
	if gspot.x >= 0:
		var gl_pid := "glow_d%d" % day_key
		if tile_map.placements.has(gl_pid):
			gl_pid = "glow_d%d_%d_%d" % [day_key, gspot.x, gspot.y]
		if tile_map.add_placement({"id": gl_pid, "kind": "glow_spot", "cx": gspot.x, "cz": gspot.y, "w": 1, "h": 1, "blocking": false}):
			glow_spot_day = day_key
			summary["glow_spawned"] = true

	# 5. Beach Manila Clam water-spurts
	var want_c := maxi(0, DAILY_CLAMS - cur_clams)
	var rng_c := IsleRngScript.for_stream(world_seed, "clam_spurts", day_key)
	for ci in range(want_c):
		var cspot := _find_clear_beach_spot(tile_map, rng_c)
		if cspot.x >= 0:
			var cpid := "clam_d%d_%d_%d" % [day_key, cspot.x, cspot.y]
			if tile_map.add_placement({"id": cpid, "kind": "clam_spurt", "cx": cspot.x, "cz": cspot.y, "w": 1, "h": 1, "blocking": false}):
				summary["clams_added"] = int(summary["clams_added"]) + 1

	return summary


# Read-only, shared by observation and the actual strike. A reload keeps the original window.
func remaining_rock_hits(pid: String, now_ms := -1, now_unix_sec := -1, combo_grace_ms: int = 0) -> int:
	var hits := int(rock_hits_today.get(pid, 0))
	if hits == 0:
		return 8
	var elapsed_ms := -1
	if rock_combo_start_ms.has(pid):
		elapsed_ms = (Time.get_ticks_msec() if now_ms < 0 else now_ms) - int(rock_combo_start_ms[pid])
	elif rock_combo_start_unix.has(pid):
		var now := int(Time.get_unix_time_from_system()) if now_unix_sec < 0 else now_unix_sec
		elapsed_ms = (now - int(rock_combo_start_unix[pid])) * 1000
	var limit_ms := ROCK_COMBO_WINDOW_MS + maxi(0, combo_grace_ms)
	return 8 - hits if elapsed_ms >= 0 and elapsed_ms <= limit_ms else 0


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
	world_seed: int,
	now_unix_sec: int = -1,
	combo_grace_ms: int = 0
) -> Dictionary:
	if tile_map == null or not tile_map.placements.has(rock_pid):
		return {"ok": false, "reason": "not_found"}
	if tile_map.write_fence:
		return {"ok": false, "reason": "map_write_fenced"}
	var rp := tile_map.placements[rock_pid] as Dictionary
	if String(rp.get("kind", "")) != "rock":
		return {"ok": false, "reason": "not_rock"}
	var eq := IsleToolRingScript.get_equipped_tool_info(pockets, db)
	var tk := String(eq.get("tool_kind", ""))
	if tk != "shovel":
		return {"ok": false, "reason": "need_shovel"}

	var rx := int(rp.get("cx", 0))
	var rz := int(rp.get("cz", 0))
	var eff_unix := now_unix_sec if now_unix_sec >= 0 else int(Time.get_unix_time_from_system())

	# Fruit stamina > 0: SMASHES the rock cleanly (remove placement & verify BEFORE consuming stamina/durability!)
	if stamina != null and stamina.current > 0:
		var rm_rk := tile_map.remove_placement(rock_pid)
		if rm_rk.is_empty():
			return {"ok": false, "reason": "map_write_fenced"}
		stamina.consume(1)
		rock_hits_today.erase(rock_pid)
		rock_combo_start_ms.erase(rock_pid)
		rock_combo_start_unix.erase(rock_pid)
		if money_rock_id == rock_pid:
			money_rock_id = ""
		var drop_c := Vector2i(rx, rz)
		if trees != null:
			trees.spawn_ground_item(drop_c.x, drop_c.y, "stone", 1)
		var dur_s := IsleToolRingScript.consume_equipped_durability(pockets, db, nook_miles)
		return {"ok": true, "smashed": true, "removed_rock": true, "item_id": "stone", "drop_cell": drop_c, "tool_broke": bool(dur_s.get("broke", false))}

	# Timed 10-second 8-hit combo! Window persisted in save so rollback/reload can NEVER reset it!
	var hits_done := int(rock_hits_today.get(rock_pid, 0))
	if hits_done >= 8:
		return {"ok": false, "reason": "rock_exhausted"}
	if hits_done > 0:
		if remaining_rock_hits(rock_pid, now_ms, eff_unix, combo_grace_ms) == 0:
			rock_hits_today[rock_pid] = 8
			rock_combo_start_ms.erase(rock_pid)
			rock_combo_start_unix.erase(rock_pid)
			# Return ok=true + expired=true so transactional commit_op persists exhaustion instead of rolling it back!
			return {"ok": true, "expired": true, "reason": "combo_window_expired"}

	# Ensure at least one free surrounding cell for drop (or wallet/ABD capacity for money rock BEFORE consuming hit!)
	var is_money := (rock_pid == money_rock_id) or bool(rp.get("money_rock", false))
	var free_cells := trees.find_free_drop_cells(rx, rz, 1) if trees != null else []
	if free_cells.is_empty():
		if not is_money:
			return {"ok": false, "reason": "surrounding_blocked"}
		var need_bells := MONEY_ROCK_SEQ[hits_done]
		if wallet == null or not wallet.can_credit_bells(need_bells):
			return {"ok": false, "reason": "wallet_and_abd_full"}

	var hit_idx := hits_done # 0..7
	if is_money:
		var bells_amt := MONEY_ROCK_SEQ[hit_idx]
		var dropped_cell := Vector2i(-1, -1)
		var placed_bag := false
		if not free_cells.is_empty():
			dropped_cell = free_cells[0]
			_mrock_seq += 1
			var bag_pid := "mrock_%d_%s_%d_%d_%d" % [daily_day_key, rock_pid, hit_idx, now_ms, _mrock_seq]
			while tile_map.placements.has(bag_pid):
				_mrock_seq += 1
				bag_pid = "mrock_%d_%s_%d_%d_%d" % [daily_day_key, rock_pid, hit_idx, now_ms, _mrock_seq]
			var bag_id := "bells_bag_1000"
			placed_bag = tile_map.add_placement({
				"id": bag_pid,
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
		if not placed_bag:
			dropped_cell = Vector2i(-1, -1)
			if wallet == null or not wallet.can_credit_bells(bells_amt):
				return {"ok": false, "reason": "drop_placement_failed"}
			var cr_m := wallet.credit_bells(bells_amt, true)
			if not bool(cr_m.get("ok", false)):
				return {"ok": false, "reason": "wallet_and_abd_full"}
		if hits_done == 0:
			rock_combo_start_ms[rock_pid] = now_ms
			rock_combo_start_unix[rock_pid] = eff_unix
		elif not rock_combo_start_ms.has(rock_pid):
			rock_combo_start_ms[rock_pid] = now_ms - (eff_unix - int(rock_combo_start_unix[rock_pid])) * 1000
		rock_hits_today[rock_pid] = hits_done + 1
		var dur_m := IsleToolRingScript.consume_equipped_durability(pockets, db, nook_miles)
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
			"tool_broke": bool(dur_m.get("broke", false)),
		}

	# Mineral rock drop: place ground item FIRST before incrementing hit counter or durability!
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
	if trees == null or trees.spawn_ground_item(dc.x, dc.y, mineral, 1).is_empty():
		return {"ok": false, "reason": "drop_placement_failed"}
	if hits_done == 0:
		rock_combo_start_ms[rock_pid] = now_ms
		rock_combo_start_unix[rock_pid] = eff_unix
	elif not rock_combo_start_ms.has(rock_pid):
		rock_combo_start_ms[rock_pid] = now_ms - (eff_unix - int(rock_combo_start_unix[rock_pid])) * 1000
	rock_hits_today[rock_pid] = hits_done + 1
	var dur := IsleToolRingScript.consume_equipped_durability(pockets, db, nook_miles)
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


func break_rock(
	rock_pid: String,
	tile_map: IsleTileMapScript,
	pockets: IslePocketsScript,
	_stamina: IsleStaminaScript,
	trees: IsleTreesScript,
	db: IsleContentDBScript,
	nook_miles: IsleNookMilesScript
) -> Dictionary:
	## Completely digs/breaks away a rock boulder with an equipped shovel (works even when stamina == 0
	## or daily rock mining hits are exhausted!). Drops 1 stone and frees the tile cleanly.
	if tile_map == null or not tile_map.placements.has(rock_pid):
		return {"ok": false, "reason": "not_found"}
	if tile_map.write_fence:
		return {"ok": false, "reason": "map_write_fenced"}
	var rp := tile_map.placements[rock_pid] as Dictionary
	if String(rp.get("kind", "")) != "rock":
		return {"ok": false, "reason": "not_rock"}
	var eq := IsleToolRingScript.get_equipped_tool_info(pockets, db)
	if String(eq.get("tool_kind", "")) != "shovel":
		return {"ok": false, "reason": "need_shovel"}

	var rx := int(rp.get("cx", 0))
	var rz := int(rp.get("cz", 0))
	if tile_map.remove_placement(rock_pid).is_empty():
		return {"ok": false, "reason": "map_write_fenced"}
	rock_hits_today.erase(rock_pid)
	rock_combo_start_ms.erase(rock_pid)
	rock_combo_start_unix.erase(rock_pid)
	if money_rock_id == rock_pid:
		money_rock_id = ""

	var drop_cell := Vector2i(-1, -1)
	if trees != null:
		if not trees.spawn_ground_item(rx, rz, "stone", 1).is_empty():
			drop_cell = Vector2i(rx, rz)
		else:
			var free_c := trees.find_free_drop_cells(rx, rz, 1)
			if not free_c.is_empty() and not trees.spawn_ground_item(free_c[0].x, free_c[0].y, "stone", 1).is_empty():
				drop_cell = free_c[0]
	var dur_s := IsleToolRingScript.consume_equipped_durability(pockets, db, nook_miles)
	if nook_miles != null:
		nook_miles.record_stat("rocks_hit", 1)
	return {
		"ok": true,
		"smashed": true,
		"removed_rock": true,
		"cell": Vector2i(rx, rz),
		"item_id": "stone",
		"drop_cell": drop_cell,
		"tool_broke": bool(dur_s.get("broke", false)),
	}


static func _is_valid_flower_or_seed_item(cand: String, db: IsleContentDBScript) -> bool:
	if cand.is_empty():
		return false
	if cand != "flower_lily_of_valley" and not cand.begins_with("flower_") and not cand.begins_with("seed_"):
		return false
	if db != null:
		if not db.has_item(cand):
			return false
		var cat := String(db.get_item(cand).get("category", ""))
		if cat != "flower" and cat != "seed":
			return false
	return true


static func resolve_flower_dig_item_id(p: Dictionary, db: IsleContentDBScript) -> String:
	## Resolves canonical pocket item ID for ANY planted flower (strictly flower/seed items only — NEVER non-flower items like gyroids!):
	##   1. Explicit `item_id` (e.g. `flower_lily_of_valley` or M7 `flower_*` items)
	##   2. Native island `def_id` (direct item if present, else matching `seed_*` packet)
	##   3. Seeded `seed_id` (e.g. `seed_rose_red`, `seed_tulip_yellow`, `seed_cosmos_white`)
	##   4. Species fallback for native flowers before M7 full flower catalog
	var iid := String(p.get("item_id", "")).strip_edges()
	if _is_valid_flower_or_seed_item(iid, db):
		return iid
	var did := String(p.get("def_id", "")).strip_edges()
	if not did.is_empty():
		if _is_valid_flower_or_seed_item(did, db):
			return did
		if did.begins_with("flower_"):
			var cand_s := "seed_" + did.trim_prefix("flower_")
			if _is_valid_flower_or_seed_item(cand_s, db):
				return cand_s
	var sid := String(p.get("seed_id", "")).strip_edges()
	if _is_valid_flower_or_seed_item(sid, db):
		return sid
	var meta_d: Dictionary = p.get("meta", {}) as Dictionary if (p.get("meta") is Dictionary) else {}
	var sp := String(meta_d.get("species", "")).strip_edges().to_lower()
	var col := String(meta_d.get("color", "")).strip_edges().to_lower()
	if not sp.is_empty() and not col.is_empty():
		var cand_mc := "flower_%s_%s" % [sp, col]
		if _is_valid_flower_or_seed_item(cand_mc, db):
			return cand_mc
	if sp.is_empty():
		var src_s := did if not did.is_empty() else iid
		for cand_sp in ["windflower", "hyacinth", "cosmos", "tulip", "pansy", "lily", "rose", "mum"]:
			if cand_sp in src_s:
				sp = cand_sp
				break
	if db != null:
		const SPECIES_DEFAULT_SEED := {
			"rose": "seed_rose_red",
			"tulip": "seed_tulip_yellow",
			"cosmos": "seed_cosmos_white",
			"lily": "seed_lily_red",
			"hyacinth": "seed_hyacinth_red",
			"pansy": "seed_pansy_red",
			"mum": "seed_mum_red",
			"windflower": "seed_windflower_red",
		}
		var mapped := String(SPECIES_DEFAULT_SEED.get(sp, ""))
		if _is_valid_flower_or_seed_item(mapped, db):
			return mapped
	return ""


static func _is_harbor_builtin_placement(p: Dictionary) -> bool:
	var md: Variant = p.get("meta", null)
	return md is Dictionary and bool((md as Dictionary).get("harbor_builtin", false))


func shovel_interact(
	cell: Vector2i,
	tile_map: IsleTileMapScript,
	pockets: IslePocketsScript,
	stamina: IsleStaminaScript,
	wallet: IsleWalletScript,
	db: IsleContentDBScript,
	nook_miles: IsleNookMilesScript,
	gyroids: Variant = null,
	season_id: String = "summer",
	cleared_override: Variant = null
) -> Dictionary:
	if tile_map == null or not tile_map.in_bounds(cell.x, cell.y):
		return {"ok": false, "reason": "oob"}
	if tile_map.write_fence:
		return {"ok": false, "reason": "map_write_fenced"}
	if tile_map.is_harbor_bay():
		return {"ok": false, "reason": "harbor_protected"}
	var eq := IsleToolRingScript.get_equipped_tool_info(pockets, db)
	if String(eq.get("tool_kind", "")) != "shovel":
		return {"ok": false, "reason": "need_shovel"}

	var existing := tile_map.get_any_placement_at(cell.x, cell.y)
	if not existing.is_empty():
		if _is_harbor_builtin_placement(existing):
			return {"ok": false, "reason": "harbor_protected"}
		var ex_copy := existing.duplicate(true)
		var kind := String(ex_copy.get("kind", ""))
		var pid := String(ex_copy.get("id", ""))
		if existing.get("meta", {}).get("locked", false):
			return {"ok": false, "reason": "locked"}
		if kind == "shrub":
			var shrub_id := String(existing.item_id)
			var data := {"growth_stage": existing.get("growth_stage", 4)}
			if not pockets.can_add(shrub_id, 1, "", data):
				return {"ok": false, "reason": "pocket_full"}
			var removed := tile_map.remove_placement(pid)
			if removed.is_empty():
				return {"ok": false, "reason": "map_write_fenced"}
			var added := pockets.add_item(shrub_id, 1, -1, "", data)
			if not added.ok:
				tile_map.add_placement(removed)
				return added
			return {"ok": true, "action": "uprooted_shrub", "item_id": shrub_id}
		# 1. Dig Glowing Spot -> update placement BEFORE granting 1,000 Bells!
		if kind == "glow_spot":
			var can_pkt := pockets.can_add("bells_bag_1000", 1)
			if not can_pkt and (wallet == null or not wallet.can_credit_bells(1000)):
				return {"ok": false, "reason": "pocket_full"}
			ex_copy["kind"] = "glow_hole"
			if not tile_map.update_placement(pid, ex_copy):
				return {"ok": false, "reason": "map_write_fenced"}
			if can_pkt:
				var ab := pockets.add_item("bells_bag_1000", 1)
				if not bool(ab.get("ok", false)):
					tile_map.update_placement(pid, existing.duplicate(true))
					return ab
			else:
				var cw := wallet.credit_bells(1000, true)
				if not bool(cw.get("ok", false)):
					tile_map.update_placement(pid, existing.duplicate(true))
					return {"ok": false, "reason": "pocket_full"}
			var dur_g := IsleToolRingScript.consume_equipped_durability(pockets, db, nook_miles)
			return {"ok": true, "action": "dug_glow_spot", "bells": 1000, "hole_id": pid, "tool_broke": bool(dur_g.get("broke", false))}

		# 2. Dig Beach Manila Clam spurt -> remove placement & verify BEFORE adding clam!
		if kind == "clam_spurt":
			if not pockets.can_add("manila_clam", 1):
				return {"ok": false, "reason": "pocket_full"}
			var rm_cl := tile_map.remove_placement(pid)
			if rm_cl.is_empty():
				return {"ok": false, "reason": "map_write_fenced"}
			var ac := pockets.add_item("manila_clam", 1)
			if not bool(ac.get("ok", false)):
				tile_map.add_placement(rm_cl)
				return ac
			var dur_c := IsleToolRingScript.consume_equipped_durability(pockets, db, nook_miles)
			if nook_miles != null:
				nook_miles.record_stat("clams_dug", 1)
			return {"ok": true, "action": "dug_clam", "item_id": "manila_clam", "tool_broke": bool(dur_c.get("broke", false))}

		# 3a. M7 Dig Gyroid Spot -> full musical gyroid!
		if kind == "gyroid_spot":
			if gyroids != null and gyroids.has_method("dig_gyroid_spot"):
				var gr: Dictionary = gyroids.call("dig_gyroid_spot", cell, tile_map, pockets, db, nook_miles) as Dictionary
				if bool(gr.get("ok", false)):
					var dur_gy := IsleToolRingScript.consume_equipped_durability(pockets, db, nook_miles)
					gr["tool_broke"] = bool(dur_gy.get("broke", false))
				return gr
			var g_md: Dictionary = ex_copy.get("meta", {}) as Dictionary if (ex_copy.get("meta") is Dictionary) else {}
			var g_fam := String(g_md.get("family_id", "gyroid_bubbloid"))
			var g_var := String(g_md.get("variant", ""))
			if not pockets.can_add(g_fam, 1, g_var):
				return {"ok": false, "reason": "pocket_full"}
			var rm_gy := tile_map.remove_placement(pid)
			if rm_gy.is_empty():
				return {"ok": false, "reason": "map_write_fenced"}
			var ag := pockets.add_item(g_fam, 1, -1, g_var)
			if not bool(ag.get("ok", false)):
				tile_map.add_placement(rm_gy)
				return ag
			return {"ok": true, "action": "dug_gyroid", "item_id": g_fam, "variant": g_var}

		# 3a2. M7 Dig back up buried gyroid fragment
		if kind == "gyroid_buried_fragment":
			if not pockets.can_add("gyroid_fragment", 1):
				return {"ok": false, "reason": "pocket_full"}
			var rm_gf := tile_map.remove_placement(pid)
			if rm_gf.is_empty():
				return {"ok": false, "reason": "map_write_fenced"}
			var agf := pockets.add_item("gyroid_fragment", 1)
			if not bool(agf.get("ok", false)):
				tile_map.add_placement(rm_gf)
				return agf
			return {"ok": true, "action": "dug_gyroid_fragment", "item_id": "gyroid_fragment"}

		# 3a3. M7 Uproot crop -> returns start_<crop_type>
		if kind == "crop":
			var c_md: Dictionary = ex_copy.get("meta", {}) as Dictionary if (ex_copy.get("meta") is Dictionary) else {}
			var ct := String(c_md.get("crop_type", "wheat"))
			var start_iid := "start_%s" % ct
			if not pockets.can_add(start_iid, 1):
				return {"ok": false, "reason": "pocket_full"}
			var rm_cr := tile_map.remove_placement(pid)
			if rm_cr.is_empty():
				return {"ok": false, "reason": "map_write_fenced"}
			var acr := pockets.add_item(start_iid, 1)
			if not bool(acr.get("ok", false)):
				tile_map.add_placement(rm_cr)
				return acr
			return {"ok": true, "action": "uprooted_crop", "item_id": start_iid}

		# 3b. Dig planted flower (Lily-of-the-Valley, M7 Mendelian flowers preserving integer genes, & native flowers) into pockets
		if kind == "flower":
			var fiid := resolve_flower_dig_item_id(ex_copy, db)
			if fiid.is_empty() or (db != null and not db.has_item(fiid)):
				return {"ok": false, "reason": "not_diggable_flower"}
			var f_meta_out := {}
			var src_fm: Dictionary = ex_copy.get("meta", {}) as Dictionary if (ex_copy.get("meta") is Dictionary) else {}
			if src_fm.has("stage"):
				f_meta_out["stage"] = clampi(int(src_fm["stage"]), 0, 3)
			if src_fm.has("genes"):
				f_meta_out["genes"] = int(src_fm["genes"])
				if src_fm.has("species"):
					f_meta_out["species"] = String(src_fm["species"])
				if src_fm.has("color"):
					f_meta_out["color"] = String(src_fm["color"])
				if bool(src_fm.get("gold_rose", false)):
					f_meta_out["gold_rose"] = true
			if not pockets.can_add(fiid, 1, "", f_meta_out):
				return {"ok": false, "reason": "pocket_full"}
			var rm_fl := tile_map.remove_placement(pid)
			if rm_fl.is_empty():
				return {"ok": false, "reason": "map_write_fenced"}
			var ar_f := pockets.add_item(fiid, 1, -1, "", f_meta_out)
			if not bool(ar_f.get("ok", false)):
				tile_map.add_placement(rm_fl)
				return ar_f
			return {"ok": true, "action": "dug_flower", "item_id": fiid, "meta": f_meta_out}

		# 4. Fill an existing hole (no durability cost!)
		if kind == "hole" or kind == "glow_hole":
			if tile_map.remove_placement(pid).is_empty():
				return {"ok": false, "reason": "map_write_fenced"}
			return {"ok": true, "action": "filled_hole"}

		# 5. Dig up a tree stump
		if kind == "stump":
			if tile_map.remove_placement(pid).is_empty():
				return {"ok": false, "reason": "map_write_fenced"}
			var dur_st := IsleToolRingScript.consume_equipped_durability(pockets, db, nook_miles)
			return {"ok": true, "action": "dug_stump", "tool_broke": bool(dur_st.get("broke", false))}

		# 6. Dig up a whole tree if fruit stamina > 0! Remove placement FIRST, then add potted_tree & consume stamina!
		if IsleTreesScript.is_tree_kind(kind):
			if stamina == null or stamina.current <= 0:
				return {"ok": false, "reason": "need_stamina_for_tree"}
			var t_meta := {
				"tree_kind": kind,
				"growth_stage": existing.get("growth_stage", 4),
				"growth_locked": existing.get("meta", {}).get("growth_locked", false),
				"tree_pid": pid,
				"subtype": String(existing.get("subtype", "")),
				"fruit_id": String(existing.get("fruit_id", "")),
				"fruit_count": int(existing.get("fruit_count", 0)),
				"fruit_regrow_day": int(existing.get("fruit_regrow_day", 0)),
			}
			if not pockets.can_add("potted_tree", 1, "", t_meta):
				return {"ok": false, "reason": "pocket_full"}
			var rm_tr := tile_map.remove_placement(pid)
			if rm_tr.is_empty():
				return {"ok": false, "reason": "map_write_fenced"}
			var at := pockets.add_item("potted_tree", 1, -1, "", t_meta)
			if not bool(at.get("ok", false)):
				tile_map.add_placement(rm_tr)
				return at
			stamina.consume(1)
			var dur_t := IsleToolRingScript.consume_equipped_durability(pockets, db, nook_miles)
			return {"ok": true, "action": "uprooted_tree", "item_id": "potted_tree", "tree_meta": t_meta, "tool_broke": bool(dur_t.get("broke", false))}

		return {"ok": false, "reason": "cell_occupied"}

	# Ambient ground flora (reeds / tall grass / wildflowers / hydrangea bushes) clears & harvests FIRST,
	# leaving the cell bare so a second shovel digs a hole!
	var active_cleared: Dictionary = (cleared_override as Dictionary) if (cleared_override is Dictionary) else cleared_ambient_flora
	var af := IsleWorldPropsScript.query_ambient_flora_at_cell(tile_map, cell.x, cell.y, season_id, active_cleared)
	if not af.is_empty():
		var harvest_iid := String(af.get("harvest_item_id", "weed_clump"))
		if db != null and not db.has_item(harvest_iid):
			harvest_iid = "weed_clump"
		if not pockets.can_add(harvest_iid, 1):
			return {"ok": false, "reason": "pocket_full"}
		var ar_af := pockets.add_item(harvest_iid, 1)
		if not bool(ar_af.get("ok", false)):
			return ar_af
		var c_idx := cell.x + cell.y * IsleTileMapScript.WIDTH
		active_cleared[c_idx] = true
		if cleared_override == null:
			ambient_flora_revision += 1
		var dur_af := IsleToolRingScript.consume_equipped_durability(pockets, db, nook_miles)
		if harvest_iid == "weed_clump" and nook_miles != null:
			nook_miles.record_stat("weeds_picked", 1)
		return {
			"ok": true,
			"action": "cleared_ambient_flora",
			"item_id": harvest_iid,
			"flora_id": String(af.get("flora_id", "")),
			"label": String(af.get("label", "")),
			"tool_broke": bool(dur_af.get("broke", false)),
		}

	# Empty land tile -> dig a fresh hole (no durability cost on empty dirt!)
	var g := tile_map.get_ground(cell.x, cell.y)
	if g != IsleTileMapScript.Ground.GRASS and g != IsleTileMapScript.Ground.BEACH:
		return {"ok": false, "reason": "cannot_dig_here"}
	if tile_map.get_path(cell.x, cell.y) != IsleTileMapScript.PathKind.NONE:
		return {"ok": false, "reason": "cannot_dig_path"}
	if tile_map.is_bridge_cell(cell.x, cell.y) or not tile_map.get_ramp_at(cell.x, cell.y).is_empty() \
		or tile_map.is_boundary_ridge(cell.x, cell.y) or tile_map.is_gatehouse_cell(cell.x, cell.y) \
		or tile_map.is_plaza_curb_clearance_cell(cell.x, cell.y) or tile_map.is_building_doorway_or_apron_cell(cell.x, cell.y) \
		or tile_map.has_low_voxel_block_in_cell(cell.x, cell.y):
		return {"ok": false, "reason": "cannot_dig_here"}
	var hpid := "hole_%d_%d" % [cell.x, cell.y]
	if not tile_map.add_placement({"id": hpid, "kind": "hole", "cx": cell.x, "cz": cell.y, "w": 1, "h": 1, "blocking": false}):
		return {"ok": false, "reason": "cannot_dig_here"}
	return {"ok": true, "action": "dug_hole", "hole_id": hpid}


static func near_large_tree(tm: IsleTileMapScript, cell: Vector2i) -> bool:
	for dx in range(-1, 2):
		for dz in range(-1, 2):
			if not dx and not dz:
				continue
			var p := tm.get_placement_at(cell.x + dx, cell.y + dz)
			if IsleTreesScript.is_tree_kind(p.get("kind", "")) and int(p.get("growth_stage", 4)) >= 3:
				return true
	return false


func plant_from_pocket(
	slot_idx: int,
	cell: Vector2i,
	tile_map: IsleTileMapScript,
	pockets: IslePocketsScript,
	db: IsleContentDBScript,
	nook_miles: IsleNookMilesScript = null,
	player_cell: Vector2i = Vector2i(-1, -1),
	flora_genetics: Variant = null,
	farming: Variant = null,
	gyroids: Variant = null,
	world_seed: int = 101,
	cur_dk: int = -1,
	raining_now: bool = false
) -> Dictionary:
	## Replants uprooted trees, saplings, M7 Mendelian flower seeds/flowers, 2.0 crop starts/pumpkins, or buries gyroid fragments!
	if tile_map == null or pockets == null or not tile_map.in_bounds(cell.x, cell.y):
		return {"ok": false, "reason": "oob"}
	if tile_map.is_harbor_bay():
		return {"ok": false, "reason": "harbor_protected"}
	if tile_map.write_fence:
		return {"ok": false, "reason": "map_write_fenced"}
	var sd := pockets.get_slot(slot_idx)
	if sd.is_empty():
		return {"ok": false, "reason": "empty_slot"}
	var iid := String(sd.get("id", ""))
	var dk_use := cur_dk if cur_dk >= 0 else daily_day_key

	# M7: Bury gyroid_fragment directly inside an existing dug hole!
	if iid == "gyroid_fragment" and gyroids != null and gyroids.has_method("bury_fragment_in_hole"):
		return gyroids.call("bury_fragment_in_hole", cell, slot_idx, tile_map, pockets, raining_now) as Dictionary

	if pockets.is_slot_locked(slot_idx):
		return {"ok": false, "reason": "locked"}
	var fruit := iid in ["fruit_apple", "fruit_pear", "fruit_peach", "fruit_cherry", "fruit_orange", "fruit_coconut"]
	var shrub := iid.begins_with("shrub_") and db.has_item(iid)
	var is_tree_item := fruit or shrub or iid in ["potted_tree", "sapling_hardwood", "sapling_cedar"]
	var is_crop_item := farming != null and (iid.begins_with("start_") or iid.begins_with("crop_pumpkin_"))
	var item_cat := db.get_item_category(iid) if db != null else ""
	var is_flower_item := db != null and (item_cat == "seed" or item_cat == "flower" or iid == "flower_lily_of_valley")
	if not is_tree_item and not is_crop_item and not is_flower_item:
		return {"ok": false, "reason": "not_plantable"}

	if is_tree_item and player_cell.x >= 0 and cell == player_cell:
		return {"ok": false, "reason": "cannot_plant_on_player"}
	var path := tile_map.get_path(cell.x, cell.y)
	var ground := tile_map.get_ground(cell.x, cell.y)
	if iid == "fruit_coconut" or (iid == "potted_tree" and sd.get("meta", {}).get("tree_kind") == "palm_tree"):
		if ground != IsleTileMapScript.Ground.BEACH and path != IsleTileMapScript.PathKind.SAND:
			return {"ok": false, "reason": "need_sand"}
	elif ground != IsleTileMapScript.Ground.GRASS or (path != IsleTileMapScript.PathKind.NONE and not (is_crop_item and path == IsleTileMapScript.PathKind.DARK_DIRT)):
		return {"ok": false, "reason": "need_grass"}
	if tile_map.is_bridge_cell(cell.x, cell.y) or not tile_map.get_ramp_at(cell.x, cell.y).is_empty() \
		or tile_map.is_boundary_ridge(cell.x, cell.y) or tile_map.is_gatehouse_cell(cell.x, cell.y) \
		or tile_map.is_plaza_curb_clearance_cell(cell.x, cell.y) or tile_map.is_building_doorway_or_apron_cell(cell.x, cell.y):
		return {"ok": false, "reason": "blocked"}
	if (is_tree_item and not shrub) and tile_map.has_any_voxel_block_in_cell(cell.x, cell.y):
		return {"ok": false, "reason": "has_voxel_blocks", "label": "此处已有砌筑方块，请先拆除"}
	if tile_map.has_low_voxel_block_in_cell(cell.x, cell.y):
		return {"ok": false, "reason": "has_voxel_blocks", "label": "此处已有砌筑方块，请先拆除"}

	var existing := tile_map.get_any_placement_at(cell.x, cell.y)
	var removed_hole: Dictionary = {}
	if not existing.is_empty():
		if String(existing.get("kind", "")) == "hole":
			removed_hole = tile_map.remove_placement(String(existing["id"]))
			if removed_hole.is_empty():
				return {"ok": false, "reason": "map_write_fenced"}
		else:
			return {"ok": false, "reason": "blocked"}

	if iid == "potted_tree":
		var raw_pt_m: Variant = sd.get("meta", {})
		var meta: Dictionary = (raw_pt_m as Dictionary) if raw_pt_m is Dictionary else {}
		var tk := String(meta.get("tree_kind", "hardwood_tree"))
		var rec := {
			"id": String(meta.get("tree_pid", "tree_replant_%d_%d_%d" % [dk_use, cell.x, cell.y])),
			"kind": tk,
			"growth_stage": meta.get("growth_stage", 4),
			"meta": {"growth_locked": meta.get("growth_locked", false)},
			"cx": cell.x,
			"cz": cell.y,
			"w": 1,
			"h": 1,
			"blocking": true,
			"player_planted": true,
		}
		if not String(meta.get("subtype", "")).is_empty():
			rec["subtype"] = String(meta["subtype"])
		if not String(meta.get("fruit_id", "")).is_empty():
			rec["fruit_id"] = String(meta["fruit_id"])
			rec["fruit_count"] = int(meta.get("fruit_count", 0))
			if int(meta.get("fruit_regrow_day", 0)) > 0:
				rec["fruit_regrow_day"] = int(meta.get("fruit_regrow_day", 0))
		if not tile_map.add_placement(rec):
			if not removed_hole.is_empty():
				tile_map.add_placement(removed_hole)
			return {"ok": false, "reason": "blocked"}
		pockets.remove_slot(slot_idx, 1)
		return {"ok": true, "planted": tk, "cell": cell}

	if is_tree_item:
		var tk := "cedar_tree" if iid == "sapling_cedar" else "hardwood_tree"
		_sapling_seq += 1
		var pid := "sapling_%d_%d" % [dk_use, _sapling_seq]
		var rec := {"id": pid, "kind": tk, "cx": cell.x, "cz": cell.y, "w": 1, "h": 1, "blocking": true, "player_planted": true, "growth_stage": 1}
		if fruit:
			tk = "palm_tree" if iid == "fruit_coconut" else "fruit_tree"
			rec.merge({"kind": tk, "fruit_id": iid, "fruit_count": 0}, true)
		elif shrub:
			tk = "shrub"
			rec.merge({"kind": tk, "item_id": iid, "growth_stage": clampi(int(sd.get("meta", {}).get("growth_stage", 1)), 1, 4)}, true)
		if not tile_map.add_placement(rec):
			if not removed_hole.is_empty():
				tile_map.add_placement(removed_hole)
			return {"ok": false, "reason": "blocked"}
		pockets.remove_slot(slot_idx, 1)
		if nook_miles != null:
			nook_miles.record_stat("trees_planted", 1)
		return {"ok": true, "planted": tk, "cell": cell}

	# M7: Crop starts & replantable colored pumpkins!
	if is_crop_item:
		var c_res: Dictionary = farming.call("plant_crop_at", iid, cell, tile_map, db, world_seed, dk_use, raining_now) as Dictionary
		if not bool(c_res.get("ok", false)):
			if not removed_hole.is_empty():
				tile_map.add_placement(removed_hole)
			return c_res
		pockets.remove_slot(slot_idx, 1)
		if nook_miles != null:
			nook_miles.record_stat("crops_planted", 1)
		c_res["planted"] = "crop"
		return c_res

	# M7: Flower seeds & dug flowers preserving Mendelian integer genes!
	if is_flower_item:
		if flora_genetics != null and flora_genetics.has_method("plant_flower_from_item"):
			var f_meta: Dictionary = (sd.get("meta", {}) as Dictionary) if (sd.get("meta") is Dictionary) else {}
			var f_res: Dictionary = flora_genetics.call("plant_flower_from_item", iid, cell, tile_map, db, dk_use, f_meta) as Dictionary
			if not bool(f_res.get("ok", false)):
				if not removed_hole.is_empty():
					tile_map.add_placement(removed_hole)
				return f_res
			pockets.remove_slot(slot_idx, 1)
			if nook_miles != null:
				nook_miles.record_stat("flowers_planted", 1)
			f_res["planted"] = "flower"
			f_res["cell"] = cell
			return f_res
		var frec := {"id": "flw_%d_%d_%d" % [dk_use, cell.x, cell.y], "kind": "flower", "cx": cell.x, "cz": cell.y, "w": 1, "h": 1, "blocking": false, "seed_id": iid}
		if not tile_map.add_placement(frec):
			if not removed_hole.is_empty():
				tile_map.add_placement(removed_hole)
			return {"ok": false, "reason": "blocked"}
		pockets.remove_slot(slot_idx, 1)
		if nook_miles != null:
			nook_miles.record_stat("flowers_planted", 1)
		return {"ok": true, "planted": "flower", "cell": cell}

	if not removed_hole.is_empty():
		tile_map.add_placement(removed_hole)
	return {"ok": false, "reason": "not_plantable"}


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
	world_seed: int,
	player_cell: Vector2i = Vector2i(-1, -1)
) -> Dictionary:
	if tile_map == null or pockets == null or not tile_map.placements.has(hole_pid):
		return {"ok": false, "reason": "no_glow_hole"}
	if tile_map.write_fence:
		return {"ok": false, "reason": "map_write_fenced"}
	var hp := (tile_map.placements[hole_pid] as Dictionary).duplicate(true)
	if String(hp.get("kind", "")) != "glow_hole":
		return {"ok": false, "reason": "not_glow_hole"}
	var hcell := Vector2i(int(hp.get("cx", -1)), int(hp.get("cz", -1)))
	if player_cell.x >= 0 and hcell == player_cell:
		return {"ok": false, "reason": "cannot_bury_on_player"}
	var sd := pockets.get_slot(slot_idx)
	var iid := String(sd.get("id", ""))
	if not iid.begins_with("bells_bag_"):
		return {"ok": false, "reason": "need_bells_bag"}
	var amt := int(db.get_item(iid).get("bells_value", 1000))
	var bag_val := compute_money_tree_bag_value(amt, world_seed, daily_day_key * 101 + int(hp.get("cx", 0)))
	hp["kind"] = "money_tree_sapling"
	hp["blocking"] = true
	hp["buried_amount"] = amt
	hp["bag_value"] = bag_val
	hp["age_days"] = 0
	# Remove non-blocking glow_hole and re-insert as blocking sapling with atomic rollback on failure!
	var removed_gh := tile_map.remove_placement(hole_pid)
	if removed_gh.is_empty():
		return {"ok": false, "reason": "map_write_fenced"}
	if not tile_map.add_placement(hp):
		tile_map.add_placement(removed_gh)
		return {"ok": false, "reason": "blocked"}
	pockets.remove_slot(slot_idx, 1)
	return {"ok": true, "buried_amount": amt, "bag_value": bag_val, "sapling_id": hole_pid, "cell": hcell}


func shake_money_tree(tree_pid: String, tile_map: IsleTileMapScript, wallet: IsleWalletScript) -> Dictionary:
	if tile_map == null or not tile_map.placements.has(tree_pid):
		return {"ok": false, "reason": "not_found"}
	if tile_map.write_fence:
		return {"ok": false, "reason": "map_write_fenced"}
	var tp := (tile_map.placements[tree_pid] as Dictionary).duplicate(true)
	if String(tp.get("kind", "")) != "money_tree":
		return {"ok": false, "reason": "not_money_tree"}
	var bags := int(tp.get("bags_left", 0))
	if bags <= 0:
		return {"ok": false, "reason": "already_harvested"}
	var bag_val := int(tp.get("bag_value", 1000))
	var total := bag_val * bags
	if wallet != null and not wallet.can_credit_bells(total):
		return {"ok": false, "reason": "wallet_and_abd_full"}
	# After harvesting once, Money Tree becomes a permanent regular hardwood tree (strictly via write_fence-guarded update!)
	tp["kind"] = "hardwood_tree"
	tp["bags_left"] = 0
	if not tile_map.update_placement(tree_pid, tp):
		return {"ok": false, "reason": "map_write_fenced"}
	if wallet != null:
		wallet.credit_bells(total, true)
	return {"ok": true, "bags": bags, "bag_value": bag_val, "total_bells": total}


static func _apply_felled_stump_fields(tp: Dictionary, day_key: int) -> void:
	var orig_k := String(tp.get("kind", "hardwood_tree"))
	if not IsleTreesScript.is_tree_kind(orig_k):
		orig_k = "hardwood_tree"
	tp["stump_origin_kind"] = orig_k
	if not String(tp.get("subtype", "")).is_empty():
		tp["stump_origin_subtype"] = String(tp.get("subtype", ""))
	if not String(tp.get("fruit_id", "")).is_empty():
		tp["stump_origin_fruit_id"] = String(tp.get("fruit_id", ""))
	var eff_dk := maxi(0, day_key)
	tp["stump_felled_day"] = eff_dk
	tp["stump_regrow_day"] = eff_dk + STUMP_REGROW_DAYS
	tp["stump_regrows"] = true
	tp["mossy"] = false
	tp["kind"] = "stump"
	tp["blocking"] = true


func _harvest_tree(tp: Dictionary, trees: IsleTreesScript, tile_map: IsleTileMapScript, world_seed: int, day: int, chops: int, wood_count: int, fell: bool) -> Dictionary:
	var fruits := maxi(0, int(tp.get("fruit_count", 0))) if fell and IsleTreesScript.is_fruit_tree(tp) else 0
	var count := wood_count + fruits
	if trees == null and count > 0:
		return {"ok": false, "reason": "surrounding_blocked"}
	var cells: Array = trees.find_free_drop_cells(int(tp.cx), int(tp.cz), count) if count > 0 else []
	if cells.size() < count:
		return {"ok": false, "reason": "surrounding_blocked"}
	var fid := String(tp.get("fruit_id", ""))
	if fruits > 0 and fid.is_empty():
		fid = trees.native_fruit if not trees.native_fruit.is_empty() else "fruit_apple"
	var woods: Array[Dictionary] = []
	var fruit_drops: Array[Dictionary] = []
	var spawned: Array[String] = []
	for i in range(count):
		var cell: Vector2i = cells[i]
		var iid := fid
		if i < wood_count:
			var rng := IsleRngScript.for_stream(world_seed, "chop_%s" % tp.id, day * 8 + chops + i)
			iid = ["wood_soft", "wood_normal", "wood_hard"][rng.randi_range(0, 2)]
		var entry := trees.spawn_ground_item(cell.x, cell.y, iid, 1)
		if entry.is_empty():
			for pid in spawned:
				tile_map.remove_placement(pid)
			return {"ok": false, "reason": "surrounding_blocked"}
		spawned.append(String(entry.id))
		var drops := woods if i < wood_count else fruit_drops
		drops.append({"item_id": iid, "cell": cell, "is_fruit": i >= wood_count})
	if fell:
		_apply_felled_stump_fields(tp, day)
		tp["fruit_count"] = 0
		if not tile_map.update_placement(String(tp.id), tp):
			for pid in spawned:
				tile_map.remove_placement(pid)
			return {"ok": false, "reason": "map_write_fenced"}
	return {"ok": true, "woods": woods, "fruits": fruit_drops}


func chop_tree(
	tree_pid: String,
	tile_map: IsleTileMapScript,
	pockets: IslePocketsScript,
	trees: IsleTreesScript,
	db: IsleContentDBScript,
	nook_miles: IsleNookMilesScript,
	world_seed: int,
	cur_day_key: int = -1
) -> Dictionary:
	if tile_map == null or not tile_map.placements.has(tree_pid):
		return {"ok": false, "reason": "not_found"}
	if tile_map.write_fence:
		return {"ok": false, "reason": "map_write_fenced"}
	if tile_map.is_harbor_bay():
		return {"ok": false, "reason": "harbor_protected"}
	var tp := (tile_map.placements[tree_pid] as Dictionary).duplicate(true)
	if _is_harbor_builtin_placement(tp):
		return {"ok": false, "reason": "harbor_protected"}
	if int(tp.get("growth_stage", 4)) < 4 or not IsleTreesScript.is_tree_kind(String(tp.get("kind", ""))):
		return {"ok": false, "reason": "not_tree"}
	var eq := IsleToolRingScript.get_equipped_tool_info(pockets, db)
	if String(eq.get("tool_kind", "")) != "axe":
		return {"ok": false, "reason": "need_axe"}

	var chops := int(tree_chops_today.get(tree_pid, 0))
	if chops >= 3 and not bool(eq.get("felling", false)):
		return {"ok": false, "reason": "tree_wood_exhausted"}

	var felled := chops + 1 >= 3 and bool(eq.get("felling", false))
	var eff_dk := cur_day_key if cur_day_key >= 0 else maxi(0, daily_day_key)
	var harvest := _harvest_tree(tp, trees, tile_map, world_seed, eff_dk, chops, int(chops < 3), felled)
	if not harvest.ok:
		return harvest
	var wood: Dictionary = harvest.woods[0] if not harvest.woods.is_empty() else {}
	var wood_id := String(wood.get("item_id", ""))
	var drop_cell: Vector2i = wood.get("cell", Vector2i(-1, -1))
	var dropped_fruits: Array = harvest.fruits
	chops = mini(3, chops + 1)
	tree_chops_today[tree_pid] = chops
	if not wood.is_empty() and nook_miles != null:
		nook_miles.record_stat("wood_chopped", 1)
	var dur := IsleToolRingScript.consume_equipped_durability(pockets, db, nook_miles)
	if felled and nook_miles != null:
		nook_miles.record_stat("trees_chopped", 1)

	return {
		"ok": true,
		"chops": chops,
		"wood_id": wood_id,
		"drop_cell": drop_cell,
		"dropped_fruits": dropped_fruits,
		"felled": felled,
		"tool_broke": bool(dur.get("broke", false)),
	}


func fell_tree(
	tree_pid: String,
	tile_map: IsleTileMapScript,
	pockets: IslePocketsScript,
	trees: IsleTreesScript,
	db: IsleContentDBScript,
	nook_miles: IsleNookMilesScript,
	world_seed: int,
	cur_day_key: int = -1,
	single_step_wood: bool = false
) -> Dictionary:
	## Chops any tree cleanly down into a stump (works with any axe!), dropping remaining wood
	## AND any unharvested fruit hanging on the tree so felling never destroys fruit or chop loot.
	## If left intact, the stump regrows back into its original tree after STUMP_REGROW_DAYS days.
	if tile_map == null or not tile_map.placements.has(tree_pid):
		return {"ok": false, "reason": "not_found"}
	if tile_map.write_fence:
		return {"ok": false, "reason": "map_write_fenced"}
	if tile_map.is_harbor_bay():
		return {"ok": false, "reason": "harbor_protected"}
	var tp := (tile_map.placements[tree_pid] as Dictionary).duplicate(true)
	if _is_harbor_builtin_placement(tp):
		return {"ok": false, "reason": "harbor_protected"}
	if int(tp.get("growth_stage", 4)) < 4 or not IsleTreesScript.is_tree_kind(String(tp.get("kind", ""))):
		return {"ok": false, "reason": "not_tree"}
	var eq := IsleToolRingScript.get_equipped_tool_info(pockets, db)
	if String(eq.get("tool_kind", "")) != "axe":
		return {"ok": false, "reason": "need_axe"}

	var eff_dk := cur_day_key if cur_day_key >= 0 else maxi(0, daily_day_key)
	var chops := int(tree_chops_today.get(tree_pid, 0))
	var rem_wood := maxi(0, 3 - chops)
	var want_wood := mini(1, rem_wood) if single_step_wood else rem_wood
	var harvest := _harvest_tree(tp, trees, tile_map, world_seed, eff_dk, chops, want_wood, true)
	if not harvest.ok:
		return harvest
	var dropped_woods: Array = harvest.woods
	var dropped_fruits: Array = harvest.fruits
	var wood_id := String(dropped_woods[0].item_id) if want_wood > 0 else ""
	var drop_cell: Vector2i = dropped_woods[0].cell if want_wood > 0 else Vector2i(-1, -1)
	if want_wood > 0 and nook_miles != null:
		nook_miles.record_stat("wood_chopped", want_wood)
	tree_chops_today[tree_pid] = 3
	var dur := IsleToolRingScript.consume_equipped_durability(pockets, db, nook_miles)
	if nook_miles != null:
		nook_miles.record_stat("trees_chopped", 1)
	return {
		"ok": true,
		"felled": true,
		"wood_id": wood_id,
		"drop_cell": drop_cell,
		"dropped_woods": dropped_woods,
		"dropped_fruits": dropped_fruits,
		"regrow_day": int(tp.get("stump_regrow_day", 0)),
		"tool_broke": bool(dur.get("broke", false)),
	}


func chop_stump(
	stump_pid: String,
	tile_map: IsleTileMapScript,
	pockets: IslePocketsScript,
	trees: IsleTreesScript,
	db: IsleContentDBScript,
	nook_miles: IsleNookMilesScript,
	world_seed: int
) -> Dictionary:
	## Permanently removes a tree stump with an axe (clears the tile completely; tree will NOT regrow!).
	if tile_map == null or not tile_map.placements.has(stump_pid):
		return {"ok": false, "reason": "not_found"}
	if tile_map.write_fence:
		return {"ok": false, "reason": "map_write_fenced"}
	if tile_map.is_harbor_bay():
		return {"ok": false, "reason": "harbor_protected"}
	var sp := tile_map.placements[stump_pid] as Dictionary
	if _is_harbor_builtin_placement(sp):
		return {"ok": false, "reason": "harbor_protected"}
	if String(sp.get("kind", "")) != "stump":
		return {"ok": false, "reason": "not_stump"}
	var eq := IsleToolRingScript.get_equipped_tool_info(pockets, db)
	if String(eq.get("tool_kind", "")) != "axe":
		return {"ok": false, "reason": "need_axe"}

	var sx := int(sp.get("cx", 0))
	var sz := int(sp.get("cz", 0))
	if tile_map.remove_placement(stump_pid).is_empty():
		return {"ok": false, "reason": "map_write_fenced"}
	tree_chops_today.erase(stump_pid)

	var wood_id := ""
	var drop_cell := Vector2i(-1, -1)
	if trees != null:
		var rng := IsleRngScript.for_stream(world_seed, "chop_stump_%s" % stump_pid, maxi(0, daily_day_key) * 5 + sx + sz)
		var cand_wood := "wood_hard" if rng.randf() < 0.45 else "wood_normal"
		if not trees.spawn_ground_item(sx, sz, cand_wood, 1).is_empty():
			wood_id = cand_wood
			drop_cell = Vector2i(sx, sz)
		else:
			var free_c := trees.find_free_drop_cells(sx, sz, 1)
			if not free_c.is_empty() and not trees.spawn_ground_item(free_c[0].x, free_c[0].y, cand_wood, 1).is_empty():
				wood_id = cand_wood
				drop_cell = free_c[0]
		if not wood_id.is_empty() and nook_miles != null:
			nook_miles.record_stat("wood_chopped", 1)

	var dur := IsleToolRingScript.consume_equipped_durability(pockets, db, nook_miles)
	return {
		"ok": true,
		"removed_stump": true,
		"cell": Vector2i(sx, sz),
		"wood_id": wood_id,
		"drop_cell": drop_cell,
		"tool_broke": bool(dur.get("broke", false)),
	}


static func _is_vaultable_water(tile_map: IsleTileMapScript, cx: int, cz: int) -> bool:
	return tile_map != null and tile_map.is_vault_water(cx, cz)


static func _vault_heights_match(h0: int, h1: int) -> bool:
	return h0 <= 1 and h1 <= 1


static func _try_vault_river_in_dir(player_cell: Vector2i, dir: Vector2i, tile_map: IsleTileMapScript) -> Dictionary:
	if not tile_map.get_walkable_land(player_cell.x, player_cell.y) or tile_map.is_bridge_cell(player_cell.x, player_cell.y):
		return {"ok": false, "reason": "invalid_takeoff"}
	var step1 := player_cell + dir
	if not _is_vaultable_water(tile_map, step1.x, step1.y):
		return {"ok": false, "reason": "no_river_ahead"}
	var base_el: int = tile_map.get_height(player_cell.x, player_cell.y)
	for dist in range(2, 6):
		var dst: Vector2i = player_cell + dir * dist
		if not tile_map.in_bounds(dst.x, dst.y):
			break
		if _is_vaultable_water(tile_map, dst.x, dst.y):
			continue
		if not tile_map.is_bridge_cell(dst.x, dst.y) and tile_map.get_walkable_land(dst.x, dst.y) and _vault_heights_match(base_el, tile_map.get_height(dst.x, dst.y)):
			return {"ok": true, "target_cell": dst, "dir": dir}
		break
	return {"ok": false, "reason": "no_landing_spot"}


static func try_vault_river(player_cell: Vector2i, facing_dir: Vector2i, tile_map: IsleTileMapScript, pockets: IslePocketsScript, db: IsleContentDBScript, allow_any_dir: bool = false) -> Dictionary:
	var eq := IsleToolRingScript.get_equipped_tool_info(pockets, db)
	if String(eq.get("tool_kind", "")) != "vault_pole":
		return {"ok": false, "reason": "need_vault_pole"}
	var dir := Vector2i(clampi(facing_dir.x, -1, 1), clampi(facing_dir.y, -1, 1))
	if dir == Vector2i.ZERO:
		dir = Vector2i(0, 1)
	elif dir.x != 0 and dir.y != 0:
		dir = Vector2i(dir.x, 0)
	var r0 := _try_vault_river_in_dir(player_cell, dir, tile_map)
	if bool(r0.get("ok", false)) or not allow_any_dir:
		return r0
	for alt_dir: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
		if alt_dir == dir:
			continue
		var ra := _try_vault_river_in_dir(player_cell, alt_dir, tile_map)
		if bool(ra.get("ok", false)):
			return ra
	return r0


static func find_vault_for_water_click(water_cell: Vector2i, player_pos: Vector3, tile_map: IsleTileMapScript) -> Dictionary:
	## Given a clicked freshwater tile, locates the best opposite-bank vault crossing (1..4 water tiles wide)
	## whose near bank is closest to the player so clicking a river with the vaulting pole vaults straight over!
	if tile_map == null or not _is_vaultable_water(tile_map, water_cell.x, water_cell.y):
		return {"ok": false}
	var best_stand := Vector2i(-1, -1)
	var best_target := Vector2i(-1, -1)
	var best_score := 1e9
	var probe_offsets: Array[Vector2i] = [Vector2i.ZERO, Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
	for off in probe_offsets:
		var wc := water_cell + off
		if not _is_vaultable_water(tile_map, wc.x, wc.y):
			continue
		var off_pen := 0.0 if off == Vector2i.ZERO else 2.2
		for axis: Vector2i in [Vector2i(1, 0), Vector2i(0, 1)]:
			var bank_a := Vector2i(-1, -1)
			var bank_b := Vector2i(-1, -1)
			for step_n in range(1, 5):
				var ca := wc - axis * step_n
				if not tile_map.in_bounds(ca.x, ca.y):
					break
				if _is_vaultable_water(tile_map, ca.x, ca.y):
					continue
				if tile_map.get_walkable_land(ca.x, ca.y):
					bank_a = ca
				break
			for step_p in range(1, 5):
				var cb := wc + axis * step_p
				if not tile_map.in_bounds(cb.x, cb.y):
					break
				if _is_vaultable_water(tile_map, cb.x, cb.y):
					continue
				if tile_map.get_walkable_land(cb.x, cb.y):
					bank_b = cb
				break
			if bank_a.x < 0 or bank_b.x < 0 or tile_map.is_bridge_cell(bank_a.x, bank_a.y) or tile_map.is_bridge_cell(bank_b.x, bank_b.y):
				continue
			var span := absi(bank_b.x - bank_a.x) + absi(bank_b.y - bank_a.y)
			if span < 2 or span > 5:
				continue
			if not _vault_heights_match(tile_map.get_height(bank_a.x, bank_a.y), tile_map.get_height(bank_b.x, bank_b.y)):
				continue
			var wa := tile_map.cell_center_world(bank_a.x, bank_a.y)
			var wb := tile_map.cell_center_world(bank_b.x, bank_b.y)
			var da := Vector2(wa.x - player_pos.x, wa.z - player_pos.z).length()
			var db_d := Vector2(wb.x - player_pos.x, wb.z - player_pos.z).length()
			var near_c := bank_a if da <= db_d else bank_b
			var far_c := bank_b if da <= db_d else bank_a
			var score := minf(da, db_d) + off_pen
			if score < best_score:
				best_score = score
				best_stand = near_c
				best_target = far_c
	if best_stand.x >= 0 and best_target.x >= 0:
		return {"ok": true, "stand_cell": best_stand, "target_cell": best_target}
	return {"ok": false}


static func try_climb_cliff(player_cell: Vector2i, facing_dir: Vector2i, tile_map: IsleTileMapScript, pockets: IslePocketsScript, db: IsleContentDBScript) -> Dictionary:
	var eq := IsleToolRingScript.get_equipped_tool_info(pockets, db)
	if String(eq.get("tool_kind", "")) != "ladder":
		return {"ok": false, "reason": "need_ladder"}
	var dir := Vector2i(clampi(facing_dir.x, -1, 1), clampi(facing_dir.y, -1, 1))
	if dir == Vector2i.ZERO:
		dir = Vector2i(0, -1)
	elif dir.x != 0 and dir.y != 0:
		dir = Vector2i(dir.x, 0)
	var cur_el: int = tile_map.get_height(player_cell.x, player_cell.y)
	for dist: int in [1, 2]:
		var dst: Vector2i = player_cell + dir * dist
		if not tile_map.in_bounds(dst.x, dst.y):
			continue
		if dist == 2:
			var mid: Vector2i = player_cell + dir
			if not tile_map.in_bounds(mid.x, mid.y) or not tile_map.get_walkable_land(mid.x, mid.y) or tile_map.get_height(mid.x, mid.y) != cur_el:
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


static func _reserved_house_construction_rect(tile_map: IsleTileMapScript) -> Rect2i:
	if tile_map == null:
		return Rect2i()
	for pv in tile_map.placements.values():
		if not (pv is Dictionary):
			continue
		var p := pv as Dictionary
		var pk := String(p.get("kind", ""))
		if (pk == "player_house" or pk == "player_tent") and bool(p.get("under_construction", false)):
			var rr: Variant = p.get("construction_target_rect", null)
			if rr is Array and (rr as Array).size() >= 4:
				var a := rr as Array
				return Rect2i(int(a[0]), int(a[1]), maxi(1, int(a[2])), maxi(1, int(a[3])))
	return Rect2i()


func _find_clear_grass_spot(tile_map: IsleTileMapScript, world_seed: int, salt: int, tag: String, need_3x3_clear: bool, checkin_clearings: Dictionary = {}) -> Vector2i:
	var rng := IsleRngScript.for_stream(world_seed, tag, salt)
	var reserved_rect := _reserved_house_construction_rect(tile_map)
	var fallback: Array = []
	for attempt in range(160 + (IsleTileMapScript.WIDTH * IsleTileMapScript.HEIGHT if need_3x3_clear else 0)):
		if attempt == 160:
			fallback = range(IsleTileMapScript.WIDTH * IsleTileMapScript.HEIGHT)
			rng.shuffle(fallback)
		var cx := rng.randi_range(12, IsleTileMapScript.WIDTH - 13) if attempt < 160 else int(fallback[attempt - 160]) % IsleTileMapScript.WIDTH
		var cz := rng.randi_range(12, IsleTileMapScript.HEIGHT - 16) if attempt < 160 else floori(float(fallback[attempt - 160]) / IsleTileMapScript.WIDTH)
		if need_3x3_clear and (tile_map.is_boundary_ridge(cx, cz) or tile_map.is_building_doorway_or_apron_cell(cx, cz) or tile_map.is_plaza_landmark_cell(cx, cz)):
			continue
		if checkin_clearings.has(Vector2i(cx, cz)) or reserved_rect.has_point(Vector2i(cx, cz)):
			continue
		if tile_map.get_ground(cx, cz) != IsleTileMapScript.Ground.GRASS:
			continue
		if tile_map.get_path(cx, cz) != IsleTileMapScript.PathKind.NONE:
			continue
		if not tile_map.get_any_placement_at(cx, cz).is_empty() or tile_map.has_low_voxel_block_in_cell(cx, cz):
			continue
		if need_3x3_clear:
			var ok3 := true
			var el: int = tile_map.get_height(cx, cz)
			for dz in range(-1, 2):
				for dx in range(-1, 2):
					if tile_map.get_ground(cx + dx, cz + dz) != IsleTileMapScript.Ground.GRASS or tile_map.get_height(cx + dx, cz + dz) != el:
						ok3 = false
						break
					if not tile_map.get_any_placement_at(cx + dx, cz + dz).is_empty() or not tile_map.get_ramp_at(cx + dx, cz + dz).is_empty() or tile_map.get_path(cx + dx, cz + dz) != IsleTileMapScript.PathKind.NONE or tile_map.has_low_voxel_block_in_cell(cx + dx, cz + dz):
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
		if tile_map.get_ground(cx, cz) == IsleTileMapScript.Ground.BEACH and tile_map.get_any_placement_at(cx, cz).is_empty() and not tile_map.has_low_voxel_block_in_cell(cx, cz):
			return Vector2i(cx, cz)
	return Vector2i(-1, -1)


func to_dict() -> Dictionary:
	var cleared_arr: Array[int] = []
	for ck in cleared_ambient_flora.keys():
		cleared_arr.append(int(ck))
	cleared_arr.sort()
	return {
		"_v": 2,
		"daily_day_key": daily_day_key,
		"money_rock_id": money_rock_id,
		"rock_hits_today": rock_hits_today.duplicate(true),
		"rock_combo_start_unix": rock_combo_start_unix.duplicate(true),
		"tree_chops_today": tree_chops_today.duplicate(true),
		"glow_spot_day": glow_spot_day,
		"mrock_seq": _mrock_seq,
		"sapling_seq": _sapling_seq,
		"cleared_ambient_flora": cleared_arr,
	}


func from_dict(d: Dictionary) -> void:
	reset_fresh(0)
	daily_day_key = int(d.get("daily_day_key", -1))
	money_rock_id = String(d.get("money_rock_id", ""))
	glow_spot_day = int(d.get("glow_spot_day", -1))
	_mrock_seq = maxi(0, int(d.get("mrock_seq", 0)))
	_sapling_seq = maxi(0, int(d.get("sapling_seq", 0)))
	var rh := d.get("rock_hits_today", {}) as Dictionary
	for k in rh.keys():
		rock_hits_today[String(k)] = clampi(int(rh[k]), 0, 8)
	var rcu := d.get("rock_combo_start_unix", {}) as Dictionary
	for k in rcu.keys():
		rock_combo_start_unix[String(k)] = int(rcu[k])
	var tc := d.get("tree_chops_today", {}) as Dictionary
	for k in tc.keys():
		tree_chops_today[String(k)] = clampi(int(tc[k]), 0, 3)
	var caf_v: Variant = d.get("cleared_ambient_flora", [])
	if caf_v is Array:
		for cv in (caf_v as Array):
			var idx := int(cv)
			if idx >= 0 and idx < IsleTileMapScript.CELL_COUNT:
				cleared_ambient_flora[idx] = true
		if not cleared_ambient_flora.is_empty():
			ambient_flora_revision += 1


func validate_state() -> Array[String]:
	var errs: Array[String] = []
	for k in rock_hits_today.keys():
		var v := int(rock_hits_today[k])
		if v < 0 or v > 8:
			errs.append("invalid_rock_hits")
			break
	return errs
