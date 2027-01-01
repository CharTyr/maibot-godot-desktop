extends RefCounted
class_name IsleFarming
## MaiValley ACNH M7 2.0 Farming Engine (6 Crops + 4-Color Pumpkins).
## - 6 crops: wheat, tomato, potato, carrot, sugarcane, pumpkin (70% orange, 10% yellow, 10% white, 10% green)
## - 4-day initial maturity (stage 0 -> 1 -> 2 -> 3 across 3 rollovers); harvest resets in-place to stage 1 (2-day regrowth!)
## - Watering yield gradient: 0 watered days -> 1, partial -> 2, all growth days watered -> 3
## - Rain/snow & Beautiful Island ordinance auto-water; supports AI resident watering (`water_crop`) & shovel uproot.

const IsleTileMapScript = preload("res://scripts/isle/world/isle_tile_map.gd")
const IsleContentDBScript = preload("res://scripts/isle/core/isle_content_db.gd")
const IslePocketsScript = preload("res://scripts/isle/player/isle_pockets.gd")
const IsleRngScript = preload("res://scripts/isle/core/isle_rng.gd")

const VALID_CROPS: Array[String] = ["wheat", "tomato", "potato", "carrot", "sugarcane", "pumpkin"]
const PUMPKIN_PRODUCE: Array[String] = ["crop_pumpkin_orange", "crop_pumpkin_yellow", "crop_pumpkin_white", "crop_pumpkin_green"]
const MAX_ISLAND_CROPS: int = 200
const CROP_PEAK_SEASONS := {
	"wheat": ["spring", "autumn"],
	"carrot": ["spring", "winter"],
	"tomato": ["summer"],
	"sugarcane": ["summer"],
	"pumpkin": ["autumn"],
	"potato": ["spring", "autumn"],
}


static func is_crop_in_season(crop_type: String, season_id: String) -> bool:
	if season_id.is_empty() or not CROP_PEAK_SEASONS.has(crop_type):
		return false
	return (CROP_PEAK_SEASONS[crop_type] as Array).has(season_id)

var total_harvested: int = 0
var harvested_by_crop: Dictionary = {} # crop_type -> int
var _import_errors: Array[String] = []


static func count_crops(tile_map: IsleTileMapScript) -> int:
	if tile_map == null:
		return 0
	var n := 0
	for pv in tile_map.placements.values():
		if pv is Dictionary and String((pv as Dictionary).get("kind", "")) == "crop":
			n += 1
	return n


static func derive_valid_produce_id(crop_type: String, stored_produce: String = "") -> String:
	if not VALID_CROPS.has(crop_type):
		return ""
	if crop_type == "pumpkin":
		return stored_produce if PUMPKIN_PRODUCE.has(stored_produce) else ""
	var expected := "crop_%s" % crop_type
	if stored_produce.is_empty() or stored_produce == expected:
		return expected
	return ""


var ranch = preload("res://scripts/isle/pasture/ranch.gd").new()


func reset_fresh() -> void:
	ranch.reset()
	total_harvested = 0
	harvested_by_crop.clear()
	_import_errors.clear()


static func crop_type_for_plantable_item(item_id: String, db: IsleContentDBScript = null) -> String:
	if item_id.begins_with("start_"):
		var ct := item_id.trim_prefix("start_")
		if VALID_CROPS.has(ct):
			return ct
	if PUMPKIN_PRODUCE.has(item_id):
		return "pumpkin"
	if db != null and db.has_item(item_id):
		var idef := db.get_item(item_id)
		var ct2 := String(idef.get("crop_type", ""))
		if VALID_CROPS.has(ct2) and (db.item_has_tag(item_id, "crop_start") or PUMPKIN_PRODUCE.has(item_id)):
			return ct2
	return ""


func plant_crop_at(
	item_id: String,
	cell: Vector2i,
	tile_map: IsleTileMapScript,
	db: IsleContentDBScript,
	world_seed: int,
	cur_dk: int,
	raining_now: bool = false
) -> Dictionary:
	if tile_map == null or tile_map.write_fence:
		return {"ok": false, "reason": "map_unavailable"}
	if count_crops(tile_map) >= MAX_ISLAND_CROPS:
		return {"ok": false, "reason": "crop_cap_reached"}
	var ct := crop_type_for_plantable_item(item_id, db)
	if ct.is_empty():
		return {"ok": false, "reason": "not_crop_start"}
	if not tile_map.in_bounds(cell.x, cell.y) or tile_map.get_ground(cell.x, cell.y) != IsleTileMapScript.Ground.GRASS:
		return {"ok": false, "reason": "must_be_grass"}
	if tile_map.get_path(cell.x, cell.y) not in [IsleTileMapScript.PathKind.NONE, IsleTileMapScript.PathKind.DARK_DIRT]:
		return {"ok": false, "reason": "path_blocks_planting"}
	if tile_map.is_boundary_ridge(cell.x, cell.y) or tile_map.is_gatehouse_cell(cell.x, cell.y) \
		or tile_map.is_plaza_curb_clearance_cell(cell.x, cell.y) or tile_map.is_building_doorway_or_apron_cell(cell.x, cell.y) \
		or tile_map.is_bridge_cell(cell.x, cell.y) or not tile_map.get_ramp_at(cell.x, cell.y).is_empty() \
		or tile_map.has_low_voxel_block_in_cell(cell.x, cell.y):
		return {"ok": false, "reason": "protected_cell"}
	if not tile_map.get_any_placement_at(cell.x, cell.y).is_empty():
		return {"ok": false, "reason": "cell_occupied"}

	var prod_id := "crop_%s" % ct
	if ct == "pumpkin":
		if PUMPKIN_PRODUCE.has(item_id):
			prod_id = item_id # Replanting a specific colored pumpkin preserves its exact color!
		else:
			var rng := IsleRngScript.for_stream(world_seed, "pumpkin_vine", cell.x * 1024 + cell.y + cur_dk * 37)
			var roll := rng.randi_range(0, 99)
			if roll < 70:
				prod_id = "crop_pumpkin_orange"
			elif roll < 80:
				prod_id = "crop_pumpkin_yellow"
			elif roll < 90:
				prod_id = "crop_pumpkin_white"
			else:
				prod_id = "crop_pumpkin_green"

	var pid := "crop_%d_%d_%d" % [cur_dk, cell.x, cell.y]
	var added := tile_map.add_placement({
		"id": pid,
		"kind": "crop",
		"item_id": "start_%s" % ct,
		"cx": cell.x,
		"cz": cell.y,
		"w": 1,
		"h": 1,
		"blocking": false,
		"meta": {
			"crop_type": ct,
			"stage": 0,
			"watered_today": raining_now,
			"dry_days": 0,
			"wilted": false,
			"watered_days": 0,
			"grow_span": 3,
			"yield_count": 1,
			"produce_id": prod_id,
			"waterers": [],
		},
	})
	if not added:
		return {"ok": false, "reason": "blocked"}
	return {"ok": true, "placement_id": pid, "crop_type": ct, "produce_id": prod_id, "cell": cell}


func water_crop_area(
	center_cell: Vector2i,
	tile_map: IsleTileMapScript,
	is_golden_can: bool = false,
	actor_id: String = "player"
) -> Dictionary:
	if tile_map == null or tile_map.write_fence:
		return {"ok": false, "reason": "map_unavailable"}
	var rad := 1 if is_golden_can else 0
	var watered_cells: Array[Vector2i] = []
	var clean_actor := actor_id.strip_edges().to_lower()
	for dz in range(-rad, rad + 1):
		for dx in range(-rad, rad + 1):
			var tx := center_cell.x + dx
			var tz := center_cell.y + dz
			if not tile_map.in_bounds(tx, tz):
				continue
			var gp := tile_map.get_ground_placement_at(tx, tz)
			if gp.is_empty() or String(gp.get("kind", "")) != "crop":
				continue
			var pid := String(gp.get("id", ""))
			var upd := gp.duplicate(true)
			var md: Dictionary = (upd.get("meta", {}) as Dictionary).duplicate(true) if (upd.get("meta") is Dictionary) else {}
			md["watered_today"] = true
			md["dry_days"] = 0
			md["wilted"] = false
			if not clean_actor.is_empty() and clean_actor != "player":
				var ws: Array = (md.get("waterers", []) as Array).duplicate() if (md.get("waterers") is Array) else []
				if not ws.has(clean_actor):
					ws.append(clean_actor)
				md["waterers"] = ws
			upd["meta"] = md
			if tile_map.update_placement(pid, upd):
				watered_cells.append(Vector2i(tx, tz))
	return {"ok": not watered_cells.is_empty(), "watered_count": watered_cells.size(), "watered_cells": watered_cells}


func harvest_crop_at(
	cell: Vector2i,
	tile_map: IsleTileMapScript,
	pockets: IslePocketsScript,
	nook_miles: Variant = null,
	_respect_ornamental: bool = false,
	raining_now: bool = false
) -> Dictionary:
	if tile_map == null or pockets == null or tile_map.write_fence:
		return {"ok": false, "reason": "missing_dep"}
	var gp := tile_map.get_ground_placement_at(cell.x, cell.y)
	if gp.is_empty() or String(gp.get("kind", "")) != "crop":
		return {"ok": false, "reason": "no_crop"}
	var pid := String(gp.get("id", ""))
	var md: Dictionary = (gp.get("meta", {}) as Dictionary).duplicate(true) if (gp.get("meta") is Dictionary) else {}
	if int(md.get("stage", 0)) < 3:
		return {"ok": false, "reason": "not_mature"}
	var ct := String(md.get("crop_type", ""))
	var prod_id := derive_valid_produce_id(ct, String(md.get("produce_id", "")))
	if prod_id.is_empty():
		return {"ok": false, "reason": "invalid_crop_produce"}
	var base_qty := clampi(int(md.get("yield_count", 1)), 1, 3)
	var lush_bonus := clampi(int(md.get("lush_bonus", 0)), 0, 1)
	var qty := base_qty + lush_bonus
	if not pockets.can_add(prod_id, qty):
		return {"ok": false, "reason": "pocket_full"}

	# Authentic 2.0 regrowth: update placement FIRST, then grant produce (with rollback if add fails)!
	var orig_gp := gp.duplicate(true)
	md["stage"] = 1
	md["watered_days"] = 0
	md["grow_span"] = 2
	md["yield_count"] = 1
	md["lush_bonus"] = 0
	md["mulched"] = false
	if raining_now:
		md["watered_today"] = true
		md["dry_days"] = 0
		md["wilted"] = false
	var upd := gp.duplicate(true)
	upd["meta"] = md
	if not tile_map.update_placement(pid, upd):
		return {"ok": false, "reason": "map_write_fenced"}
	var ar := pockets.add_item(prod_id, qty)
	if not bool(ar.get("ok", false)):
		tile_map.update_placement(pid, orig_gp)
		return ar
	total_harvested += qty
	harvested_by_crop[ct] = int(harvested_by_crop.get(ct, 0)) + qty
	if nook_miles != null and nook_miles.has_method("record_stat"):
		nook_miles.call("record_stat", "crops_harvested", qty)
	return {"ok": true, "produce_id": prod_id, "crop_type": ct, "qty": qty, "lush_bonus": lush_bonus, "cell": cell}


static func has_unwatered_or_wilted_crop(tile_map: IsleTileMapScript) -> bool:
	if tile_map == null or tile_map.is_harbor_bay():
		return false
	for pv in tile_map.placements.values():
		if not (pv is Dictionary) or String((pv as Dictionary).get("kind", "")) != "crop":
			continue
		var md: Dictionary = ((pv as Dictionary).get("meta", {}) as Dictionary) if ((pv as Dictionary).get("meta") is Dictionary) else {}
		if not bool(md.get("watered_today", false)) or bool(md.get("wilted", false)) or int(md.get("dry_days", 0)) > 0:
			return true
	return false


func sync_rain_watering(tile_map: IsleTileMapScript) -> Array[Vector2i]:
	var touched: Dictionary = {}
	if tile_map == null or tile_map.write_fence or tile_map.is_harbor_bay():
		return []
	for pid_v in tile_map.placements.keys():
		var pid := String(pid_v)
		var p := tile_map.placements[pid] as Dictionary
		if String(p.get("kind", "")) != "crop":
			continue
		var md: Dictionary = (p.get("meta", {}) as Dictionary).duplicate(true) if (p.get("meta") is Dictionary) else {}
		if bool(md.get("watered_today", false)) and not bool(md.get("wilted", false)) and int(md.get("dry_days", 0)) == 0:
			continue
		md["watered_today"] = true
		md["dry_days"] = 0
		md["wilted"] = false
		var upd := p.duplicate(true)
		upd["meta"] = md
		if tile_map.update_placement(pid, upd):
			touched[IsleTileMapScript.cell_to_acre(int(p.get("cx", 0)), int(p.get("cz", 0)))] = true
	var out: Array[Vector2i] = []
	for ak in touched.keys():
		out.append(ak as Vector2i)
	return out


func count_unwatered_for_resident(tile_map: IsleTileMapScript, _cid: String = "") -> int:
	if tile_map == null:
		return 0
	var n := 0
	for pv in tile_map.placements.values():
		if pv is Dictionary and String((pv as Dictionary).get("kind", "")) == "crop":
			var md: Dictionary = ((pv as Dictionary).get("meta", {}) as Dictionary) if ((pv as Dictionary).get("meta") is Dictionary) else {}
			if int(md.get("stage", 0)) < 3 and not bool(md.get("watered_today", false)):
				n += 1
	return n


func on_day_rollover(
	tile_map: IsleTileMapScript,
	is_forward_hw: bool,
	rained_yesterday: bool,
	raining_today: bool,
	is_beautiful: bool,
	season_id: String = ""
) -> Dictionary:
	if tile_map == null or tile_map.write_fence:
		return {"grown": 0, "matured": 0, "wilted": 0, "lush": 0, "touched_acres": []}
	var touched: Dictionary = {}
	var grown := 0
	var matured := 0
	var wilted_n := 0
	var lush_n := 0
	var auto_wet := is_beautiful or raining_today

	for pid_v in tile_map.placements.keys():
		var pid := String(pid_v)
		var p := tile_map.placements[pid] as Dictionary
		if String(p.get("kind", "")) != "crop":
			continue
		var upd := p.duplicate(true)
		var md: Dictionary = (upd.get("meta", {}) as Dictionary).duplicate(true) if (upd.get("meta") is Dictionary) else {}
		var ct_c := String(md.get("crop_type", ""))
		var stg := clampi(int(md.get("stage", 0)), 0, 3)
		var gspan := maxi(1, int(md.get("grow_span", 3)))
		var was_wet := bool(md.get("watered_today", false)) or rained_yesterday or is_beautiful
		var was_mulched := bool(md.get("mulched", false))
		var in_season := is_crop_in_season(ct_c, season_id)
		var dry_d := clampi(int(md.get("dry_days", 0)), 0, 7)
		if is_forward_hw:
			if was_wet or auto_wet:
				dry_d = 0
			else:
				dry_d = mini(7, dry_d + 1)
		elif auto_wet:
			dry_d = 0
		var is_wilted := (dry_d >= 2) and (not auto_wet)
		var is_lush := (not is_wilted) and (in_season or was_mulched)
		if is_forward_hw and stg < 3:
			var wdays := maxi(0, int(md.get("watered_days", 0))) + (1 if was_wet else 0)
			md["watered_days"] = wdays
			stg = mini(3, stg + 1)
			md["stage"] = stg
			grown += 1
			if stg == 3:
				if wdays <= 0:
					md["yield_count"] = 1
				elif wdays < gspan:
					md["yield_count"] = 2
				else:
					md["yield_count"] = 3
				md["lush_bonus"] = 1 if (was_mulched or (in_season and wdays >= gspan)) else 0
				matured += 1
			touched[IsleTileMapScript.cell_to_acre(int(p.get("cx", 0)), int(p.get("cz", 0)))] = true
		if bool(md.get("wilted", false)) != is_wilted or bool(md.get("lush", false)) != is_lush:
			touched[IsleTileMapScript.cell_to_acre(int(p.get("cx", 0)), int(p.get("cz", 0)))] = true
		md["dry_days"] = dry_d
		md["wilted"] = is_wilted
		md["lush"] = is_lush
		if is_wilted:
			wilted_n += 1
		if is_lush:
			lush_n += 1
		md["watered_today"] = auto_wet
		md["waterers"] = []
		upd["meta"] = md
		tile_map.update_placement(pid, upd)

	var out_ac: Array[Vector2i] = []
	for ak in touched.keys():
		out_ac.append(ak as Vector2i)
	return {"grown": grown, "matured": matured, "wilted": wilted_n, "lush": lush_n, "touched_acres": out_ac}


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


static func _parse_finite_int_in_range(raw: Variant, lo: int, hi: int) -> int:
	if raw is int:
		var iv := int(raw)
		return iv if (iv >= lo and iv <= hi) else (lo - 1)
	if raw is float:
		var fv := float(raw)
		if is_finite(fv) and absf(fv) <= 9007199254740991.0 and fv == floor(fv):
			var iv2 := int(fv)
			return iv2 if (iv2 >= lo and iv2 <= hi) else (lo - 1)
	return lo - 1


func validate_state(tile_map: IsleTileMapScript = null) -> Array[String]:
	var errs: Array[String] = _import_errors.duplicate()
	if not ranch.valid(tile_map): errs.append("invalid_ranch")
	if total_harvested < 0:
		errs.append("negative_total_harvested")
	if tile_map != null:
		for pv in tile_map.placements.values():
			if not (pv is Dictionary):
				continue
			var p := pv as Dictionary
			if String(p.get("kind", "")) != "crop":
				continue
			var md: Dictionary = (p.get("meta", {}) as Dictionary) if (p.get("meta") is Dictionary) else {}
			var ct := String(md.get("crop_type", ""))
			if not VALID_CROPS.has(ct):
				errs.append("unknown_crop_type_%s" % ct)
			else:
				var stored_p := String(md.get("produce_id", ""))
				if derive_valid_produce_id(ct, stored_p).is_empty():
					errs.append("invalid_crop_produce_%s" % stored_p)
			var raw_stg: Variant = md.get("stage", -1)
			if _parse_finite_int_in_range(raw_stg, 0, 3) < 0:
				errs.append("invalid_crop_stage_%s" % str(raw_stg))
			var raw_yc: Variant = md.get("yield_count", 0)
			if _parse_finite_int_in_range(raw_yc, 1, 3) < 1:
				errs.append("invalid_crop_yield_%s" % str(raw_yc))
			var raw_wd: Variant = md.get("watered_days", 0)
			if _parse_finite_int_in_range(raw_wd, 0, 10) < 0:
				errs.append("invalid_crop_watered_days_%s" % str(raw_wd))
			if md.has("dry_days"):
				var raw_dd: Variant = md["dry_days"]
				if _parse_finite_int_in_range(raw_dd, 0, 7) < 0:
					errs.append("invalid_crop_dry_days_%s" % str(raw_dd))
			if md.has("lush_bonus"):
				var raw_lb: Variant = md["lush_bonus"]
				if _parse_finite_int_in_range(raw_lb, 0, 1) < 0:
					errs.append("invalid_crop_lush_bonus_%s" % str(raw_lb))
	return errs


func to_dict() -> Dictionary:
	return {
		"ranch": ranch.data.duplicate(true),
		"total_harvested": total_harvested,
		"harvested_by_crop": harvested_by_crop.duplicate(true),
	}


func from_dict(d: Dictionary) -> void:
	reset_fresh()
	if d.is_empty():
		return
	if not ranch.restore(d.get("ranch", {})): _import_errors.append("invalid_ranch_data")
	total_harvested = _read_strict_int(d, "total_harvested", 0)
	var hc_v: Variant = d.get("harvested_by_crop", {})
	if hc_v is Dictionary:
		for k in (hc_v as Dictionary).keys():
			var ks := String(k)
			if not VALID_CROPS.has(ks):
				_import_errors.append("unknown_harvested_crop_%s" % ks)
			else:
				var rv: Variant = (hc_v as Dictionary)[k]
				if rv is int and int(rv) >= 0:
					harvested_by_crop[ks] = int(rv)
				elif rv is float:
					var fv := float(rv)
					if is_finite(fv) and fv == floor(fv) and fv >= 0.0 and fv <= 9007199254740991.0:
						harvested_by_crop[ks] = int(fv)
					else:
						_import_errors.append("invalid_harvested_count_%s" % ks)
				else:
					_import_errors.append("invalid_harvested_count_%s" % ks)
	else:
		_import_errors.append("invalid_harvested_by_crop_type")
