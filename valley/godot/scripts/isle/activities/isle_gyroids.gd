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

	# 3. 35% daily beach gyroid_fragment wash-up (with Lake District ROCK_SHORE / lakeside fallback!)
	if not existing_beach_frag and rng.randi_range(1, 100) <= 35:
		var beach_spots: Array[Vector2i] = []
		for cz in range(12, IsleTileMapScript.HEIGHT - 6):
			for cx in range(8, IsleTileMapScript.WIDTH - 8):
				if tile_map.get_ground(cx, cz) == IsleTileMapScript.Ground.BEACH and _is_valid_gyroid_spawn_cell(tile_map, cx, cz):
					beach_spots.append(Vector2i(cx, cz))
		if beach_spots.is_empty():
			# Lake District has 0 BEACH tiles: wash up on walkable ROCK_SHORE first, else lakeside L1 GRASS banks!
			var lake_grass_fallback: Array[Vector2i] = []
			for cz in range(62, IsleTileMapScript.HEIGHT - 3):
				for cx in range(10, IsleTileMapScript.WIDTH - 10):
					if tile_map.get_height(cx, cz) > 1 or not tile_map.get_walkable_land(cx, cz):
						continue
					if not _is_valid_gyroid_spawn_cell(tile_map, cx, cz):
						continue
					var g_sh := tile_map.get_ground(cx, cz)
					if g_sh == IsleTileMapScript.Ground.ROCK_SHORE:
						beach_spots.append(Vector2i(cx, cz))
					elif g_sh == IsleTileMapScript.Ground.GRASS:
						for nb: Vector2i in [Vector2i(cx, cz + 1), Vector2i(cx, cz - 1), Vector2i(cx - 1, cz), Vector2i(cx + 1, cz)]:
							if tile_map.in_bounds(nb.x, nb.y) and tile_map.get_ground(nb.x, nb.y) == IsleTileMapScript.Ground.SEA:
								lake_grass_fallback.append(Vector2i(cx, cz))
								break
			if beach_spots.is_empty():
				beach_spots = lake_grass_fallback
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
		var iid := String(it.get("id", ""))
		if not db.gyroids_by_id.has(iid):
			continue
		var md: Dictionary = (it.get("meta", {}) as Dictionary) if (it.get("meta") is Dictionary) else {}
		if bool(md.get("muted", false)):
			continue
		var gdef := db.gyroids_by_id[iid] as Dictionary
		var smask := int(gdef.get("step_mask", 21845))
		if ((smask >> step16) & 1) == 1:
			var timbre := String(gdef.get("timbre", "bubble_pop"))
			var hz := float(gdef.get("base_hz", 440.0)) * pitch_mult
			if audio_ctx != null and audio_ctx.is_inside_tree():
				ValleyToyboxSfxScript.play_gyroid_percussion(timbre, hz, audio_ctx)
			triggered.append({
				"uid": String(it.get("uid", "")),
				"family_id": iid,
				"timbre": timbre,
				"hz": hz,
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
