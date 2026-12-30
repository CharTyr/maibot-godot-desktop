extends RefCounted
class_name IsleGyroids
## MaiValley ACNH M7 Rainy-Day Musical Gyroids Engine.
## - Beach `gyroid_fragment` wash-up -> bury in hole + water/rain (steams!) -> matures at 05:00 into `gyroid_spot`
## - Post-rain 05:00 wild spawn of 1-2 `gyroid_spot` on empty grass (cap 4 un-dug spots)
## - Shovel dig into full musical Gyroid furniture; indoor placement syncs zero-drift to 16-step jukebox music!

const IsleTileMapScript = preload("res://scripts/isle/world/isle_tile_map.gd")
const IsleContentDBScript = preload("res://scripts/isle/core/isle_content_db.gd")
const IslePocketsScript = preload("res://scripts/isle/player/isle_pockets.gd")
const IsleRngScript = preload("res://scripts/isle/core/isle_rng.gd")
const ValleyToyboxSfxScript = preload("res://scripts/valley_toybox_sfx.gd")

const WILD_FAMILIES: Array[String] = [
	"gyroid_bubbloid",
	"gyroid_woodtok",
	"gyroid_marimba",
	"gyroid_shaker",
	"gyroid_bassboom",
	"gyroid_ocarina",
	"gyroid_chimebell",
	"gyroid_springboing",
]
const ALL_FAMILIES: Array[String] = [
	"gyroid_bubbloid",
	"gyroid_woodtok",
	"gyroid_marimba",
	"gyroid_shaker",
	"gyroid_bassboom",
	"gyroid_ocarina",
	"gyroid_chimebell",
	"gyroid_springboing",
	"gyroid_beidou",
]
const MAX_WILD_GYROID_SPOTS: int = 4
const TUNING_PATTERN_COUNT: int = 4
const TUNING_PITCH_SEMIS: Array[int] = [-5, -3, 0, 2, 4, 7]
const OUTDOOR_JAM_SOURCE_IDS: Array[String] = [
	"camp_radio",
	"furn_record_player",
	"furn_campfire",
]

var total_dug: int = 0
var discovered_families: Dictionary = {} # family_id -> true
var _import_errors: Array[String] = []


func reset_fresh() -> void:
	total_dug = 0
	discovered_families.clear()
	_import_errors.clear()


func bury_fragment_in_hole(
	hole_cell: Vector2i,
	pocket_slot: int,
	tile_map: IsleTileMapScript,
	pockets: IslePocketsScript,
	raining_now: bool = false
) -> Dictionary:
	if tile_map == null or pockets == null or tile_map.write_fence:
		return {"ok": false, "reason": "missing_dep"}
	var sd := pockets.get_slot(pocket_slot)
	if sd.is_empty() or String(sd.get("id", "")) != "gyroid_fragment":
		return {"ok": false, "reason": "not_gyroid_fragment"}
	var gp := tile_map.get_ground_placement_at(hole_cell.x, hole_cell.y)
	if gp.is_empty() or String(gp.get("kind", "")) != "hole":
		return {"ok": false, "reason": "need_dug_hole"}
	var pid := String(gp.get("id", ""))
	var upd := gp.duplicate(true)
	upd["kind"] = "gyroid_buried_fragment"
	upd["item_id"] = "gyroid_fragment"
	upd["meta"] = {"watered": raining_now}
	if not tile_map.update_placement(pid, upd):
		return {"ok": false, "reason": "map_write_fenced"}
	pockets.remove_slot(pocket_slot, 1)
	return {"ok": true, "placement_id": pid, "cell": hole_cell, "watered": raining_now}


func water_buried_area(center_cell: Vector2i, tile_map: IsleTileMapScript, is_golden_can: bool = false) -> Dictionary:
	if tile_map == null or tile_map.write_fence:
		return {"ok": false, "reason": "map_unavailable"}
	var rad := 1 if is_golden_can else 0
	var watered_cells: Array[Vector2i] = []
	for dz in range(-rad, rad + 1):
		for dx in range(-rad, rad + 1):
			var tx := center_cell.x + dx
			var tz := center_cell.y + dz
			if not tile_map.in_bounds(tx, tz):
				continue
			var gp := tile_map.get_ground_placement_at(tx, tz)
			if gp.is_empty() or String(gp.get("kind", "")) != "gyroid_buried_fragment":
				continue
			var pid := String(gp.get("id", ""))
			var upd := gp.duplicate(true)
			var md: Dictionary = (upd.get("meta", {}) as Dictionary).duplicate(true) if (upd.get("meta") is Dictionary) else {}
			md["watered"] = true
			upd["meta"] = md
			if tile_map.update_placement(pid, upd):
				watered_cells.append(Vector2i(tx, tz))
	return {"ok": not watered_cells.is_empty(), "watered_count": watered_cells.size(), "watered_cells": watered_cells}


func dig_gyroid_spot(
	cell: Vector2i,
	tile_map: IsleTileMapScript,
	pockets: IslePocketsScript,
	db: IsleContentDBScript,
	nook_miles: Variant = null
) -> Dictionary:
	if tile_map == null or pockets == null or tile_map.write_fence:
		return {"ok": false, "reason": "missing_dep"}
	var gp := tile_map.get_ground_placement_at(cell.x, cell.y)
	if gp.is_empty() or String(gp.get("kind", "")) != "gyroid_spot":
		return {"ok": false, "reason": "no_gyroid_spot"}
	var pid := String(gp.get("id", ""))
	var md: Dictionary = (gp.get("meta", {}) as Dictionary) if (gp.get("meta") is Dictionary) else {}
	var fam := String(md.get("family_id", ""))
	if not WILD_FAMILIES.has(fam):
		return {"ok": false, "reason": "invalid_wild_gyroid_family"}
	var var_s := String(md.get("variant", ""))
	if not pockets.can_add(fam, 1, var_s):
		return {"ok": false, "reason": "pocket_full"}
	var removed := tile_map.remove_placement(pid)
	if removed.is_empty():
		return {"ok": false, "reason": "map_write_fenced"}
	var ar := pockets.add_item(fam, 1, -1, var_s)
	if not bool(ar.get("ok", false)):
		tile_map.add_placement(removed)
		return ar
	total_dug += 1
	discovered_families[fam] = true
	if nook_miles != null and nook_miles.has_method("record_stat"):
		nook_miles.call("record_stat", "gyroids_dug", 1)
	var nm := db.get_item_name(fam) if db != null else fam
	return {"ok": true, "action": "dug_gyroid", "item_id": fam, "variant": var_s, "name": nm}


static func _pick_wild_family_and_variant(db: IsleContentDBScript, rng: Variant) -> Dictionary:
	var fam := WILD_FAMILIES[int(rng.call("randi_range", 0, WILD_FAMILIES.size() - 1))]
	var var_s := ""
	if db != null and db.gyroids_by_id.has(fam):
		var vars: Array = (db.gyroids_by_id[fam] as Dictionary).get("variants", []) as Array
		if not vars.is_empty():
			var_s = String(vars[int(rng.call("randi_range", 0, vars.size() - 1))])
	return {"family_id": fam, "variant": var_s}


static func _snap_pitch_semi(semi: int) -> int:
	var best: int = 0
	var best_dist: int = 999
	for cand in TUNING_PITCH_SEMIS:
		var d: int = absi(semi - cand)
		if d < best_dist or (d == best_dist and absi(cand) < absi(best)):
			best_dist = d
			best = cand
	return best


static func _resolve_pattern_mask(base_mask: int, pattern_idx: int) -> int:
	var m: int = base_mask & 0xFFFF
	if m == 0:
		m = 21845
	var pi: int = clampi(pattern_idx, 0, TUNING_PATTERN_COUNT - 1)
	match pi:
		0:
			return m
		1:
			return ((m << 1) | (m >> 15)) & 0xFFFF
		2:
			var sparse: int = 0
			var keep: bool = true
			for bit_i in range(16):
				if ((m >> bit_i) & 1) == 1:
					if keep:
						sparse |= (1 << bit_i)
					keep = not keep
			return sparse if sparse != 0 else m
		_:
			var shifted: int = (((m << 1) | (m >> 15)) & 0xFFFF) & ((~m) & 0xFFFF)
			var flourish: int = 0
			var add_hit: bool = true
			for bit_i in range(16):
				if ((shifted >> bit_i) & 1) == 1:
					if add_hit:
						flourish |= (1 << bit_i)
					add_hit = not add_hit
			var out_m: int = (m | flourish) & 0xFFFF
			return out_m if out_m != m else ((m | 0x2222) & 0xFFFF)


func get_gyroid_tuning(meta: Dictionary) -> Dictionary:
	return {
		"pattern_idx": clampi(int(meta.get("pattern_idx", 0)), 0, TUNING_PATTERN_COUNT - 1),
		"pitch_semi": _snap_pitch_semi(int(meta.get("pitch_semi", 0))),
		"muted": bool(meta.get("muted", false)),
	}


func set_gyroid_tuning(
	meta: Dictionary,
	pattern_idx: int,
	pitch_semi: int,
	muted: bool = false
) -> Dictionary:
	var out: Dictionary = meta.duplicate(true) if meta.is_read_only() else meta
	out["pattern_idx"] = clampi(pattern_idx, 0, TUNING_PATTERN_COUNT - 1)
	out["pitch_semi"] = _snap_pitch_semi(pitch_semi)
	out["muted"] = muted
	return out


func cycle_gyroid_tuning(meta: Dictionary, field: String = "auto") -> Dictionary:
	## Per-gyroid 2-tap consonant tuning helper inside furniture meta:
	## - pattern_idx (0..3)
	## - pitch_semi locked to major-pentatonic [-5, -3, 0, 2, 4, 7]
	## - muted (bool)
	var cur := get_gyroid_tuning(meta)
	var next_pat: int = int(cur["pattern_idx"])
	var next_semi: int = int(cur["pitch_semi"])
	var next_muted: bool = bool(cur["muted"])
	var semi_idx: int = TUNING_PITCH_SEMIS.find(next_semi)
	if semi_idx < 0:
		semi_idx = TUNING_PITCH_SEMIS.find(0)
	match field.strip_edges().to_lower():
		"mute":
			next_muted = not next_muted
		"pattern":
			next_pat = (next_pat + 1) % TUNING_PATTERN_COUNT
			next_muted = false
		"pitch":
			next_semi = TUNING_PITCH_SEMIS[(semi_idx + 1) % TUNING_PITCH_SEMIS.size()]
			next_muted = false
		_:
			if next_muted:
				next_muted = false
			else:
				next_pat = (next_pat + 1) % TUNING_PATTERN_COUNT
				if next_pat == 0:
					next_semi = TUNING_PITCH_SEMIS[(semi_idx + 1) % TUNING_PITCH_SEMIS.size()]
	return set_gyroid_tuning(meta, next_pat, next_semi, next_muted)


func is_outdoor_jam_source(
	placement: Dictionary,
	off_light_pids: Dictionary = {},
	inactive_music_pids: Dictionary = {}
) -> bool:
	if placement.is_empty():
		return false
	var pk := String(placement.get("kind", ""))
	if not pk.is_empty() and pk != "furniture":
		return false
	var iid := String(placement.get("item_id", placement.get("def_id", "")))
	if not OUTDOOR_JAM_SOURCE_IDS.has(iid):
		return false
	var pid := String(placement.get("id", ""))
	var md: Dictionary = (placement.get("meta", {}) as Dictionary) if (placement.get("meta") is Dictionary) else {}
	if iid == "furn_campfire":
		if not pid.is_empty() and off_light_pids.has(pid):
			return false
		if bool(md.get("extinguished", false)):
			return false
		return bool(md.get("lit", true))
	if not pid.is_empty() and inactive_music_pids.has(pid):
		return false
	return bool(md.get("playing", true))


func get_outdoor_jam_sources(
	tile_map: IsleTileMapScript,
	off_light_pids: Dictionary = {},
	inactive_music_pids: Dictionary = {}
) -> Array[Dictionary]:
	var sources: Array[Dictionary] = []
	if tile_map == null:
		return sources
	for pid_v in tile_map.placements.keys():
		var pv: Variant = tile_map.placements[pid_v]
		if not (pv is Dictionary):
			continue
		var p := pv as Dictionary
		if not is_outdoor_jam_source(p, off_light_pids, inactive_music_pids):
			continue
		var pid := String(p.get("id", String(pid_v)))
		var iid := String(p.get("item_id", p.get("def_id", "")))
		var cx := int(p.get("cx", 0))
		var cz := int(p.get("cz", 0))
		var w_t := maxi(1, int(p.get("w", 1)))
		var h_t := maxi(1, int(p.get("h", 1)))
		var wx := IsleTileMapScript.ORIGIN_X + (float(cx) + float(w_t) * 0.5) * IsleTileMapScript.TILE_SIZE_M
		var wz := IsleTileMapScript.ORIGIN_Z + (float(cz) + float(h_t) * 0.5) * IsleTileMapScript.TILE_SIZE_M
		var wy := IsleTileMapScript.tier_y(tile_map.get_height(cx, cz))
		var md: Dictionary = (p.get("meta", {}) as Dictionary).duplicate(true) if (p.get("meta") is Dictionary) else {}
		sources.append({
			"pid": pid,
			"item_id": iid,
			"cx": cx,
			"cz": cz,
			"world_pos": Vector3(wx, wy, wz),
			"meta": md,
		})
	sources.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return String(a["pid"]) < String(b["pid"])
	)
	return sources


func get_nearby_jam_gyroids(
	tile_map: IsleTileMapScript,
	origin_pos: Vector3,
	radius_m: float = 10.0,
	include_muted: bool = false
) -> Array[Dictionary]:
	## Returns placed outdoor gyroids within radius_m (XZ) of an active jam hub
	## (camp_radio / furn_record_player / lit furn_campfire), ready to pass directly
	## into evaluate_music_step().
	var found: Array[Dictionary] = []
	if tile_map == null or not origin_pos.is_finite() or radius_m <= 0.0:
		return found
	for pid_v in tile_map.placements.keys():
		var pv: Variant = tile_map.placements[pid_v]
		if not (pv is Dictionary):
			continue
		var p := pv as Dictionary
		var pk := String(p.get("kind", ""))
		if not pk.is_empty() and pk != "furniture":
			continue
		var iid := String(p.get("item_id", p.get("def_id", "")))
		if not ALL_FAMILIES.has(iid):
			continue
		var md: Dictionary = (p.get("meta", {}) as Dictionary) if (p.get("meta") is Dictionary) else {}
		var tuning := get_gyroid_tuning(md)
		if not include_muted and bool(tuning["muted"]):
			continue
		var pid := String(p.get("id", String(pid_v)))
		var cx := int(p.get("cx", 0))
		var cz := int(p.get("cz", 0))
		var w_t := maxi(1, int(p.get("w", 1)))
		var h_t := maxi(1, int(p.get("h", 1)))
		var wx := IsleTileMapScript.ORIGIN_X + (float(cx) + float(w_t) * 0.5) * IsleTileMapScript.TILE_SIZE_M
		var wz := IsleTileMapScript.ORIGIN_Z + (float(cz) + float(h_t) * 0.5) * IsleTileMapScript.TILE_SIZE_M
		var wy := IsleTileMapScript.tier_y(tile_map.get_height(cx, cz))
		var wp := Vector3(wx, wy, wz)
		var dist_m := Vector2(wp.x - origin_pos.x, wp.z - origin_pos.z).length()
		if dist_m <= radius_m:
			found.append({
				"uid": pid,
				"pid": pid,
				"id": iid,
				"item_id": iid,
				"cx": cx,
				"cz": cz,
				"world_pos": wp,
				"dist_m": dist_m,
				"meta": tuning,
			})
	found.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var da := float(a["dist_m"])
		var db_v := float(b["dist_m"])
		if absf(da - db_v) > 0.0001:
			return da < db_v
		return String(a["uid"]) < String(b["uid"])
	)
	return found


func get_washup_shore_cells(tile_map: IsleTileMapScript) -> Array[Vector2i]:
	## W0-7: Resolves valid daily gyroid_fragment wash-up cells across both Island BEACH
	## and Lake District ROCK_SHORE (with lakeside L1 GRASS bank fallback).
	var spots: Array[Vector2i] = []
	if tile_map == null:
		return spots
	if tile_map.is_lake():
		var lake_grass_fallback: Array[Vector2i] = []
		for cz in range(6, IsleTileMapScript.HEIGHT - 3):
			for cx in range(6, IsleTileMapScript.WIDTH - 6):
				if tile_map.get_height(cx, cz) > 1 or not tile_map.get_walkable_land(cx, cz):
					continue
				if not _is_valid_gyroid_spawn_cell(tile_map, cx, cz):
					continue
				var g_sh := tile_map.get_ground(cx, cz)
				if g_sh == IsleTileMapScript.Ground.ROCK_SHORE:
					spots.append(Vector2i(cx, cz))
				elif g_sh == IsleTileMapScript.Ground.GRASS:
					for nb: Vector2i in [Vector2i(cx, cz + 1), Vector2i(cx, cz - 1), Vector2i(cx - 1, cz), Vector2i(cx + 1, cz)]:
						if tile_map.in_bounds(nb.x, nb.y) and tile_map.get_ground(nb.x, nb.y) == IsleTileMapScript.Ground.SEA:
							lake_grass_fallback.append(Vector2i(cx, cz))
							break
		return spots if not spots.is_empty() else lake_grass_fallback
	for cz in range(12, IsleTileMapScript.HEIGHT - 6):
		for cx in range(8, IsleTileMapScript.WIDTH - 8):
			if tile_map.get_ground(cx, cz) == IsleTileMapScript.Ground.BEACH and _is_valid_gyroid_spawn_cell(tile_map, cx, cz):
				spots.append(Vector2i(cx, cz))
	if not spots.is_empty():
		return spots
	var shore_fallback: Array[Vector2i] = []
	for cz in range(6, IsleTileMapScript.HEIGHT - 3):
		for cx in range(6, IsleTileMapScript.WIDTH - 6):
			if tile_map.get_height(cx, cz) > 1 or not tile_map.get_walkable_land(cx, cz):
				continue
			if not _is_valid_gyroid_spawn_cell(tile_map, cx, cz):
				continue
			if tile_map.get_ground(cx, cz) == IsleTileMapScript.Ground.ROCK_SHORE:
				shore_fallback.append(Vector2i(cx, cz))
	return shore_fallback


static func _is_valid_gyroid_spawn_cell(tile_map: IsleTileMapScript, cx: int, cz: int) -> bool:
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


func on_day_rollover(
	tile_map: IsleTileMapScript,
	db: IsleContentDBScript,
	world_seed: int,
	dk: int,
	is_forward_hw: bool,
	rained_yesterday: bool,
	_raining_today: bool
) -> Dictionary:
	if tile_map == null or tile_map.write_fence or not is_forward_hw:
		return {"matured": 0, "wild_spawned": 0, "beach_fragments": 0, "touched_acres": []}
	var touched: Dictionary = {}
	var matured := 0
	var wild_spawned := 0
	var beach_frags := 0
	var rng := IsleRngScript.for_stream(world_seed, "gyroids_rollover", dk)

	# 1. Mature watered (or rained-on) buried gyroid fragments into full gyroid_spots!
	var existing_spots := 0
	var existing_beach_frag := false
	for pid_v in tile_map.placements.keys():
		var pid := String(pid_v)
		var p := tile_map.placements[pid] as Dictionary
		var k := String(p.get("kind", ""))
		if k == "gyroid_spot":
			existing_spots += 1
		elif k == "ground_item" and String(p.get("item_id", "")) == "gyroid_fragment" and not bool(p.get("player_dropped", false)):
			existing_beach_frag = true
		elif k == "gyroid_buried_fragment":
			var md: Dictionary = (p.get("meta", {}) as Dictionary) if (p.get("meta") is Dictionary) else {}
			if bool(md.get("watered", false)) or rained_yesterday:
				var pick := _pick_wild_family_and_variant(db, rng)
				var upd := p.duplicate(true)
				upd["kind"] = "gyroid_spot"
				upd["item_id"] = String(pick["family_id"])
				upd["meta"] = {"family_id": String(pick["family_id"]), "variant": String(pick["variant"]), "from_fragment": true}
				if tile_map.update_placement(pid, upd):
					matured += 1
					existing_spots += 1
					touched[IsleTileMapScript.cell_to_acre(int(p.get("cx", 0)), int(p.get("cz", 0)))] = true

	# 2. Rainy-day next-morning wild gyroid spawns (1-2 spots on open grass, cap 4 un-dug spots!)
	if rained_yesterday and existing_spots < MAX_WILD_GYROID_SPOTS:
		var reserved_rect := Rect2i()
		for pv_r in tile_map.placements.values():
			if pv_r is Dictionary:
				var pr := pv_r as Dictionary
				var prk := String(pr.get("kind", ""))
				if (prk == "player_house" or prk == "player_tent") and bool(pr.get("under_construction", false)):
					var rra: Variant = pr.get("construction_target_rect", null)
					if rra is Array and (rra as Array).size() >= 4:
						var ra := rra as Array
						reserved_rect = Rect2i(int(ra[0]), int(ra[1]), maxi(1, int(ra[2])), maxi(1, int(ra[3])))
					break
		var want := mini(rng.randi_range(1, 2), MAX_WILD_GYROID_SPOTS - existing_spots)
		var grass_spots: Array[Vector2i] = []
		for cz in range(14, IsleTileMapScript.HEIGHT - 14, 2):
			for cx in range(14, IsleTileMapScript.WIDTH - 14, 2):
				if reserved_rect.has_area() and reserved_rect.has_point(Vector2i(cx, cz)):
					continue
				if tile_map.get_ground(cx, cz) == IsleTileMapScript.Ground.GRASS and tile_map.get_path(cx, cz) == IsleTileMapScript.PathKind.NONE and _is_valid_gyroid_spawn_cell(tile_map, cx, cz):
					grass_spots.append(Vector2i(cx, cz))
		for si in range(want):
			if grass_spots.is_empty():
				break
			var idx := rng.randi_range(0, grass_spots.size() - 1)
			var sc := grass_spots[idx]
			grass_spots.remove_at(idx)
			var pick2 := _pick_wild_family_and_variant(db, rng)
			var gpid := "gyr_w%d_%d_%d" % [dk, sc.x, sc.y]
			if tile_map.add_placement({
				"id": gpid, "kind": "gyroid_spot", "item_id": String(pick2["family_id"]),
				"cx": sc.x, "cz": sc.y, "w": 1, "h": 1, "blocking": false,
				"meta": {"family_id": String(pick2["family_id"]), "variant": String(pick2["variant"]), "wild": true},
			}):
				wild_spawned += 1
				touched[IsleTileMapScript.cell_to_acre(sc.x, sc.y)] = true

	# 3. 35% daily beach gyroid_fragment wash-up (with W0-7 Lake District ROCK_SHORE support!)
	if not existing_beach_frag and rng.randi_range(1, 100) <= 35:
		var beach_spots := get_washup_shore_cells(tile_map)
		if not beach_spots.is_empty():
			var bc := beach_spots[rng.randi_range(0, beach_spots.size() - 1)]
			var fpid := "gfrag_d%d_%d_%d" % [dk, bc.x, bc.y]
			if tile_map.add_placement({
				"id": fpid, "kind": "ground_item", "item_id": "gyroid_fragment",
				"cx": bc.x, "cz": bc.y, "w": 1, "h": 1, "blocking": false, "player_dropped": false,
			}):
				beach_frags = 1
				touched[IsleTileMapScript.cell_to_acre(bc.x, bc.y)] = true

	var out_ac: Array[Vector2i] = []
	for ak in touched.keys():
		out_ac.append(ak as Vector2i)
	return {"matured": matured, "wild_spawned": wild_spawned, "beach_fragments": beach_frags, "touched_acres": out_ac}


func evaluate_music_step(
	step_idx: int,
	song_def: Dictionary,
	room_items: Array,
	db: IsleContentDBScript,
	audio_ctx: Node = null
) -> Array[Dictionary]:
	## Zero-drift 16-step beat sync for all unmuted gyroids placed in the active room!
	## Returns list of triggered gyroid pulse dicts `{uid, family_id, timbre, hz}`.
	var triggered: Array[Dictionary] = []
	if db == null or room_items.is_empty():
		return triggered
	var step16 := posmod(step_idx, 16)
	var root_hz := float(song_def.get("root_hz", 261.63))
	var semitone_shift := int(roundf(12.0 * log(maxf(root_hz, 80.0) / 261.63) / log(2.0)))
	var pitch_mult := pow(2.0, float(semitone_shift) / 12.0)

	for it_v in room_items:
		if not (it_v is Dictionary):
			continue
		var it := it_v as Dictionary
		var iid := String(it.get("id", it.get("item_id", "")))
		if not db.gyroids_by_id.has(iid):
			continue
		var md: Dictionary = (it.get("meta", {}) as Dictionary) if (it.get("meta") is Dictionary) else {}
		var tuning := get_gyroid_tuning(md)
		if bool(tuning["muted"]):
			continue
		var pat_idx: int = int(tuning["pattern_idx"])
		var pitch_semi: int = int(tuning["pitch_semi"])
		var gdef := db.gyroids_by_id[iid] as Dictionary
		var smask := _resolve_pattern_mask(int(gdef.get("step_mask", 21845)), pat_idx)
		if ((smask >> step16) & 1) == 1:
			var timbre := String(gdef.get("timbre", "bubble_pop"))
			var tune_mult := pow(2.0, float(pitch_semi) / 12.0)
			var hz := float(gdef.get("base_hz", 440.0)) * pitch_mult * tune_mult
			var wp_v: Variant = it.get("world_pos", Vector3.INF)
			var world_pos: Vector3 = (wp_v as Vector3) if (wp_v is Vector3) else Vector3.INF
			if audio_ctx != null and audio_ctx.is_inside_tree():
				ValleyToyboxSfxScript.play_gyroid_percussion(timbre, hz, audio_ctx, 0.0, "Music", world_pos)
			triggered.append({
				"uid": String(it.get("uid", it.get("pid", ""))),
				"family_id": iid,
				"timbre": timbre,
				"hz": hz,
				"pattern_idx": pat_idx,
				"pitch_semi": pitch_semi,
				"world_pos": world_pos,
			})
	return triggered


func _read_strict_int(d: Dictionary, key: String, default_val: int) -> int:
	if not d.has(key):
		return default_val
	var raw: Variant = d[key]
	if raw is int:
		return int(raw)
	if raw is float:
		var fv := float(raw)
		if not is_finite(fv) or absf(fv) > 9007199254740991.0 or fv != floor(fv):
			_import_errors.append("non_integer_%s" % key)
			return default_val
		return int(fv)
	_import_errors.append("invalid_type_%s" % key)
	return default_val


func validate_state(tile_map: IsleTileMapScript = null) -> Array[String]:
	var errs: Array[String] = _import_errors.duplicate()
	if total_dug < 0:
		errs.append("negative_total_dug")
	for fk in discovered_families.keys():
		if not ALL_FAMILIES.has(String(fk)):
			errs.append("unknown_discovered_gyroid_%s" % String(fk))
	if tile_map != null:
		for pv in tile_map.placements.values():
			if not (pv is Dictionary):
				continue
			var p := pv as Dictionary
			var pk := String(p.get("kind", ""))
			if pk == "gyroid_spot":
				var md: Dictionary = (p.get("meta", {}) as Dictionary) if (p.get("meta") is Dictionary) else {}
				var fam := String(md.get("family_id", ""))
				if not WILD_FAMILIES.has(fam):
					errs.append("invalid_wild_gyroid_spot_family_%s" % fam)
				var iid_s := String(p.get("item_id", ""))
				if not iid_s.is_empty() and iid_s != fam:
					errs.append("gyroid_spot_item_mismatch_%s" % iid_s)
			elif pk == "gyroid_buried_fragment":
				if String(p.get("item_id", "")) != "gyroid_fragment":
					errs.append("invalid_buried_gyroid_item_%s" % String(p.get("item_id", "")))
	return errs


func to_dict() -> Dictionary:
	return {
		"total_dug": total_dug,
		"discovered_families": discovered_families.duplicate(true),
	}


func from_dict(d: Dictionary) -> void:
	reset_fresh()
	if d.is_empty():
		return
	total_dug = _read_strict_int(d, "total_dug", 0)
	var df_v: Variant = d.get("discovered_families", {})
	if df_v is Dictionary:
		for k in (df_v as Dictionary).keys():
			var ks := String(k)
			var val: Variant = (df_v as Dictionary)[k]
			if not ALL_FAMILIES.has(ks):
				_import_errors.append("unknown_discovered_gyroid_%s" % ks)
			elif not (val is bool) or not bool(val):
				_import_errors.append("invalid_discovered_gyroid_flag_%s" % ks)
			else:
				discovered_families[ks] = true
	else:
		_import_errors.append("invalid_discovered_families_type")
