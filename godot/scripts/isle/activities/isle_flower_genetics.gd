extends RefCounted
class_name IsleFlowerGenetics
## MaiValley ACNH M7 8-Species Mendelian Flower Genetics Engine.
## - Single-byte integer genotype packing: genes_u8 = (S << 6) | (W << 4) | (Y << 2) | R (each locus in {0, 1, 2}, NEVER 3!)
## - Exact 81-state 4-locus Rose table (unique Blue Rose 2220 == 42) + 7 x 27-state 3-locus tables
## - Golden Watering Can (durability_max == 0) 3x3 watering + Black Rose `gold_primed` -> `flower_rose_gold`
## - Strict Gold Rose sterility (Gold x Gold NEVER breeds Gold!)
## - Up to 5 distinct AI resident/visitor waterers (+75% bonus!), deterministic 05:00 partner-first breeding & island cap 300.

const IsleTileMapScript = preload("res://scripts/isle/world/isle_tile_map.gd")
const IsleContentDBScript = preload("res://scripts/isle/core/isle_content_db.gd")
const IsleRngScript = preload("res://scripts/isle/core/isle_rng.gd")
const IsleBuildingSitesScript = preload("res://scripts/isle/facilities/isle_building_sites.gd")

const VALID_SPECIES: Array[String] = ["rose", "tulip", "cosmos", "lily", "pansy", "hyacinth", "windflower", "mum"]
const VISITOR_BONUS_PCT: Array[int] = [0, 15, 25, 35, 50, 75]
const POLLINATOR_BONUS_PCT: int = 10 # G9 butterfly/bee perch_flower (+10%, clamped inside mini(95, ...))
const MAX_ISLAND_FLOWERS: int = 300
const MAX_DAILY_NEW_FLOWERS: int = 15
const FLOWER_PEAK_SEASONS := {
	"tulip": ["spring"],
	"hyacinth": ["spring"],
	"rose": ["spring", "summer"],
	"lily": ["summer"],
	"cosmos": ["autumn"],
	"mum": ["autumn"],
	"pansy": ["winter", "spring"],
	"windflower": ["winter", "spring"],
}


static func is_flower_in_season(species: String, season_id: String) -> bool:
	if season_id.is_empty() or not FLOWER_PEAK_SEASONS.has(species):
		return false
	return (FLOWER_PEAK_SEASONS[species] as Array).has(season_id)


static func is_contained_flower(md: Dictionary) -> bool:
	return bool(md.get("contained", false)) or bool(md.get("locked", false))

var bootstrapped: bool = false
var hybrids_bred_count: int = 0
var discovered_flowers: Dictionary = {} # item_id -> true
var _import_errors: Array[String] = []


func reset_fresh() -> void:
	bootstrapped = false
	hybrids_bred_count = 0
	discovered_flowers.clear()
	_import_errors.clear()


static func pack_genes(r: int, y: int, w: int, s: int = 0) -> int:
	return (clampi(s, 0, 2) << 6) | (clampi(w, 0, 2) << 4) | (clampi(y, 0, 2) << 2) | clampi(r, 0, 2)


static func unpack_genes(g: int) -> Vector4i:
	return Vector4i(g & 3, (g >> 2) & 3, (g >> 4) & 3, (g >> 6) & 3)


static func is_valid_genes_u8(g: int, loci_count: int) -> bool:
	if g < 0 or g > 255:
		return false
	var v := unpack_genes(g)
	if v.x > 2 or v.y > 2 or v.z > 2 or v.w > 2:
		return false
	if loci_count < 4 and v.w != 0:
		return false
	return true


static func parse_gene_str(gene_str: String) -> int:
	var s := gene_str.strip_edges()
	var r := int(s.substr(0, 1)) if s.length() >= 1 else 0
	var y := int(s.substr(1, 1)) if s.length() >= 2 else 0
	var w := int(s.substr(2, 1)) if s.length() >= 3 else 0
	var b := int(s.substr(3, 1)) if s.length() >= 4 else 0
	return pack_genes(r, y, w, b)


static func table_index_rose(g: int) -> int:
	var v := unpack_genes(g)
	return ((v.x * 3 + v.y) * 3 + v.z) * 3 + v.w


static func table_index_3gene(g: int) -> int:
	var v := unpack_genes(g)
	return (v.x * 3 + v.y) * 3 + v.z


static func resolve_phenotype(species: String, g: int, db: IsleContentDBScript) -> String:
	if db == null or not db.flower_species.has(species):
		return "red"
	var sp := db.flower_species[species] as Dictionary
	var loci := int(sp.get("loci", 3))
	if not is_valid_genes_u8(g, loci):
		return "red"
	if loci == 4:
		var t81: Array = sp.get("phenotype_table_81", []) as Array
		var idx := table_index_rose(g)
		if idx >= 0 and idx < t81.size():
			return String(t81[idx])
	else:
		var t27: Array = sp.get("phenotype_table_27", []) as Array
		var idx2 := table_index_3gene(g)
		if idx2 >= 0 and idx2 < t27.size():
			return String(t27[idx2])
	return "red"


static func get_seed_genes_u8(species: String, color: String, db: IsleContentDBScript) -> int:
	if db != null and db.flower_species.has(species):
		var sp := db.flower_species[species] as Dictionary
		var sg: Dictionary = sp.get("seed_genes", {}) as Dictionary
		if sg.has(color):
			return parse_gene_str(String(sg[color]))
		# Fallback: find first matching phenotype entry in table
		var loci := int(sp.get("loci", 3))
		var tbl: Array = (sp.get("phenotype_table_81", []) if loci == 4 else sp.get("phenotype_table_27", [])) as Array
		for i in range(tbl.size()):
			if String(tbl[i]) == color:
				if loci == 4:
					var sv := i % 3
					var wv := (i / 3) % 3
					var yv := (i / 9) % 3
					var rv := (i / 27) % 3
					return pack_genes(rv, yv, wv, sv)
				else:
					var wv3 := i % 3
					var yv3 := (i / 3) % 3
					var rv3 := (i / 9) % 3
					return pack_genes(rv3, yv3, wv3, 0)
	return pack_genes(2, 0, 0, 0)


static func _sample_gamete(locus_val: int, rng: Variant) -> int:
	if locus_val <= 0:
		return 0
	if locus_val >= 2:
		return 1
	return int(rng.call("randi_range", 0, 1))


static func cross_genes(genes_a: int, genes_b: int, loci_count: int, rng: Variant) -> int:
	var a := unpack_genes(genes_a)
	var b := unpack_genes(genes_b)
	var r := _sample_gamete(a.x, rng) + _sample_gamete(b.x, rng)
	var y := _sample_gamete(a.y, rng) + _sample_gamete(b.y, rng)
	var w := _sample_gamete(a.z, rng) + _sample_gamete(b.z, rng)
	var s := 0
	if loci_count == 4:
		s = _sample_gamete(a.w, rng) + _sample_gamete(b.w, rng)
	return pack_genes(r, y, w, s)


func backfill_legacy_flowers(tile_map: IsleTileMapScript, db: IsleContentDBScript) -> int:
	## Idempotent one-time v6 -> v7 migration backfill assigning exact 8-bit genes to legacy flowers.
	if tile_map == null or db == null:
		bootstrapped = true
		return 0
	if tile_map.write_fence:
		return 0
	var fixed := 0
	var keys := tile_map.placements.keys()
	for pid_v in keys:
		var pid := String(pid_v)
		var p_ro: Dictionary = tile_map.placements[pid] as Dictionary
		if String(p_ro.get("kind", "")) != "flower":
			continue
		var iid := String(p_ro.get("item_id", ""))
		var raw_md: Variant = p_ro.get("meta", {})
		var md_ro: Dictionary = (raw_md as Dictionary) if raw_md is Dictionary else {}
		if iid == "flower_lily_of_valley":
			if not bool(md_ro.get("sterile", false)):
				var p_l := p_ro.duplicate(true)
				var md_l: Dictionary = (p_l.get("meta", {}) as Dictionary) if (p_l.get("meta") is Dictionary) else {}
				md_l["sterile"] = true
				md_l["trample_immune"] = true
				p_l["meta"] = md_l
				if tile_map.update_placement(pid, p_l):
					fixed += 1
			continue
		if md_ro.has("genes") and md_ro.has("species") and md_ro.has("color"):
			continue
		var p: Dictionary = p_ro.duplicate(true)
		var md: Dictionary = md_ro.duplicate(true)
		var sp := String(md.get("species", "")).strip_edges().to_lower()
		var col := String(md.get("color", "")).strip_edges().to_lower()
		var src := iid if not iid.is_empty() else (String(p.get("def_id", "")) if not String(p.get("def_id", "")).is_empty() else String(p.get("seed_id", "")))
		if sp.is_empty():
			for cand in VALID_SPECIES:
				if cand in src:
					sp = cand
					break
		if sp.is_empty():
			sp = "rose"
		if col.is_empty():
			for c_cand in ["gold", "blue", "purple", "black", "orange", "pink", "white", "yellow", "green", "red"]:
				if src.ends_with("_" + c_cand):
					col = c_cand
					break
		if col.is_empty():
			col = "red"
		if sp == "windflower" and col == "yellow":
			col = "orange"
		var is_gold := (sp == "rose" and col == "gold")
		var g_u8 := pack_genes(2, 0, 0, 0) if is_gold else get_seed_genes_u8(sp, col, db)
		var norm_col := "gold" if is_gold else resolve_phenotype(sp, g_u8, db)
		md["species"] = sp
		md["color"] = norm_col
		md["genes"] = g_u8
		md["stage"] = clampi(int(md.get("stage", 3)), 1, 3)
		md["watered_today"] = bool(md.get("watered_today", false))
		md["waterers"] = []
		md["visitor_water_count"] = 0
		md["pity_days"] = clampi(int(md.get("pity_days", 0)), 0, 20)
		if is_gold:
			md["gold_rose"] = true
			md["sterile_gold"] = true
		p["item_id"] = "flower_%s_%s" % [sp, norm_col]
		if p.has("def_id"):
			p["def_id"] = p["item_id"]
		if p.has("seed_id"):
			p.erase("seed_id")
		p["meta"] = md
		if tile_map.update_placement(pid, p):
			discovered_flowers[String(p["item_id"])] = true
			fixed += 1
	bootstrapped = true
	return fixed


static func count_flowers(tile_map: IsleTileMapScript) -> int:
	if tile_map == null:
		return 0
	var n := 0
	for pv in tile_map.placements.values():
		if pv is Dictionary and String((pv as Dictionary).get("kind", "")) == "flower":
			n += 1
	return n


func plant_flower_from_item(
	item_id: String,
	cell: Vector2i,
	tile_map: IsleTileMapScript,
	db: IsleContentDBScript,
	day_key: int,
	extra_meta: Dictionary = {}
) -> Dictionary:
	if tile_map == null or db == null or tile_map.write_fence:
		return {"ok": false, "reason": "map_unavailable"}
	if count_flowers(tile_map) >= MAX_ISLAND_FLOWERS:
		return {"ok": false, "reason": "flower_cap_reached"}
	if not tile_map.in_bounds(cell.x, cell.y) or tile_map.get_ground(cell.x, cell.y) != IsleTileMapScript.Ground.GRASS:
		return {"ok": false, "reason": "must_be_grass"}
	if tile_map.get_path(cell.x, cell.y) not in [IsleTileMapScript.PathKind.NONE, IsleTileMapScript.PathKind.DARK_DIRT]:
		return {"ok": false, "reason": "path_blocks_planting"}
	if _is_flower_cell_protected(tile_map, cell.x, cell.y):
		return {"ok": false, "reason": "protected_cell"}
	if not tile_map.get_any_placement_at(cell.x, cell.y).is_empty():
		return {"ok": false, "reason": "cell_occupied"}

	if item_id == "flower_lily_of_valley":
		var pid_l := "lily_p_%d_%d_%d" % [day_key, cell.x, cell.y]
		var ok_l := tile_map.add_placement({
			"id": pid_l, "player_planted": true, "kind": "flower", "item_id": "flower_lily_of_valley",
			"cx": cell.x, "cz": cell.y, "w": 1, "h": 1, "blocking": false,
			"meta": {"stage": 3, "sterile": true, "trample_immune": true},
		})
		return {"ok": ok_l, "placement_id": pid_l, "item_id": "flower_lily_of_valley"}

	var idef := db.get_item(item_id)
	if idef.is_empty():
		return {"ok": false, "reason": "unknown_item"}
	var sp := String(idef.get("species", "")).strip_edges().to_lower()
	var col := String(idef.get("flower_color", "")).strip_edges().to_lower()
	if sp.is_empty():
		for cand in VALID_SPECIES:
			if cand in item_id:
				sp = cand
				break
	if not VALID_SPECIES.has(sp):
		return {"ok": false, "reason": "not_a_flower"}
	if col.is_empty():
		for c_cand in ["gold", "blue", "purple", "black", "orange", "pink", "white", "yellow", "green", "red"]:
			if item_id.ends_with("_" + c_cand):
				col = c_cand
				break
	if col.is_empty():
		col = "red"

	var sp_def := db.flower_species.get(sp, {}) as Dictionary
	var loci := int(sp_def.get("loci", 3))
	var is_seed := (String(idef.get("category", "")) == "seed")
	var is_gold := (sp == "rose" and col == "gold")
	var g_u8 := 0
	if not is_seed and extra_meta.has("genes") and is_valid_genes_u8(int(extra_meta["genes"]), loci):
		g_u8 = int(extra_meta["genes"])
	else:
		g_u8 = pack_genes(2, 0, 0, 0) if is_gold else get_seed_genes_u8(sp, col, db)
	var final_col := "gold" if is_gold else resolve_phenotype(sp, g_u8, db)
	var final_iid := "flower_%s_%s" % [sp, final_col]
	var pid := "flw_%d_%d_%d" % [day_key, cell.x, cell.y]
	var init_stg := 1 if is_seed else clampi(int(extra_meta.get("stage", 3)), 0, 3)
	var md := {
		"species": sp,
		"color": final_col,
		"genes": g_u8,
		"stage": init_stg,
		"watered_today": false,
		"waterers": [],
		"visitor_water_count": 0,
		"pity_days": 0,
	}
	if is_gold:
		md["gold_rose"] = true
		md["sterile_gold"] = true
	var added := tile_map.add_placement({
		"id": pid,
		"player_planted": true,
		"kind": "flower",
		"item_id": final_iid,
		"cx": cell.x,
		"cz": cell.y,
		"w": 1,
		"h": 1,
		"blocking": false,
		"meta": md,
	})
	if not added:
		return {"ok": false, "reason": "blocked"}
	discovered_flowers[final_iid] = true
	return {"ok": true, "placement_id": pid, "item_id": final_iid, "genes": g_u8, "color": final_col}


func water_flower_area(
	center_cell: Vector2i,
	tile_map: IsleTileMapScript,
	is_golden_can: bool = false,
	actor_id: String = "player"
) -> Dictionary:
	## Ordinary can waters 1 cell; Golden Watering Can (durability_max == 0) waters 3x3 & primes Black Roses for Gold Rose!
	if tile_map == null or tile_map.write_fence:
		return {"ok": false, "reason": "map_unavailable"}
	var rad := 1 if is_golden_can else 0
	var watered_cells: Array[Vector2i] = []
	var gold_primed_cells: Array[Vector2i] = []
	var visitor_added := 0
	var clean_actor := actor_id.strip_edges().to_lower()
	var is_visitor := (not clean_actor.is_empty() and clean_actor != "player")

	for dz in range(-rad, rad + 1):
		for dx in range(-rad, rad + 1):
			var tx := center_cell.x + dx
			var tz := center_cell.y + dz
			if not tile_map.in_bounds(tx, tz):
				continue
			var gp := tile_map.get_ground_placement_at(tx, tz)
			if gp.is_empty() or String(gp.get("kind", "")) != "flower":
				continue
			var g_md_pre: Dictionary = (gp.get("meta", {}) as Dictionary) if (gp.get("meta") is Dictionary) else {}
			if String(gp.get("item_id", "")) == "flower_lily_of_valley" or bool(g_md_pre.get("sterile", false)):
				continue
			var pid := String(gp.get("id", ""))
			var upd := gp.duplicate(true)
			var md: Dictionary = (upd.get("meta", {}) as Dictionary).duplicate(true) if (upd.get("meta") is Dictionary) else {}
			md["watered_today"] = true
			md["dry_days"] = 0
			md["wilted"] = false
			if is_golden_can and String(md.get("species", "")) == "rose" and String(md.get("color", "")) == "black":
				md["gold_primed"] = true
				gold_primed_cells.append(Vector2i(tx, tz))
			if is_visitor:
				var ws: Array = (md.get("waterers", []) as Array).duplicate() if (md.get("waterers") is Array) else []
				if not ws.has(clean_actor) and ws.size() < 5:
					ws.append(clean_actor)
					visitor_added += 1
				md["waterers"] = ws
				md["visitor_water_count"] = mini(5, ws.size())
			upd["meta"] = md
			if tile_map.update_placement(pid, upd):
				watered_cells.append(Vector2i(tx, tz))

	return {
		"ok": not watered_cells.is_empty(),
		"watered_count": watered_cells.size(),
		"watered_cells": watered_cells,
		"gold_primed_count": gold_primed_cells.size(),
		"visitor_added": visitor_added,
	}


func count_unwatered_for_resident(tile_map: IsleTileMapScript, cid: String) -> int:
	if tile_map == null:
		return 0
	var clean := cid.strip_edges().to_lower()
	var n := 0
	for pv in tile_map.placements.values():
		if pv is Dictionary and String((pv as Dictionary).get("kind", "")) == "flower":
			if String((pv as Dictionary).get("item_id", "")) == "flower_lily_of_valley":
				continue
			var md: Dictionary = ((pv as Dictionary).get("meta", {}) as Dictionary) if ((pv as Dictionary).get("meta") is Dictionary) else {}
			if bool(md.get("sterile", false)) or bool(md.get("gold_rose", false)) or bool(md.get("sterile_gold", false)) or is_contained_flower(md):
				continue
			var ws: Array = md.get("waterers", []) as Array if (md.get("waterers") is Array) else []
			if not ws.has(clean) and ws.size() < 5:
				n += 1
	return n


func peek_nearest_garden_target(tile_map: IsleTileMapScript, from_cell: Vector2i, cid: String, max_dist: int = 24) -> Dictionary:
	if tile_map == null:
		return {}
	var clean := cid.strip_edges().to_lower()
	var best := {}
	var best_d := max_dist + 1
	for pv in tile_map.placements.values():
		if not (pv is Dictionary):
			continue
		var p := pv as Dictionary
		var k := String(p.get("kind", ""))
		if k != "flower" and k != "crop":
			continue
		var md: Dictionary = (p.get("meta", {}) as Dictionary) if (p.get("meta") is Dictionary) else {}
		if k == "flower":
			if String(p.get("item_id", "")) == "flower_lily_of_valley" or bool(md.get("sterile", false)) or bool(md.get("gold_rose", false)) or bool(md.get("sterile_gold", false)) or is_contained_flower(md):
				continue
			var ws: Array = md.get("waterers", []) as Array if (md.get("waterers") is Array) else []
			if ws.has(clean) or ws.size() >= 5:
				continue
		else:
			if bool(md.get("watered_today", false)) or (int(md.get("stage", 0)) >= 3 and not bool(md.get("wilted", false))):
				continue
		var cx := int(p.get("cx", 0))
		var cz := int(p.get("cz", 0))
		var d: int = absi(cx - from_cell.x) + absi(cz - from_cell.y)
		if d < best_d:
			best_d = d
			best = {
				"kind": k,
				"cx": cx,
				"cz": cz,
				"species_or_crop": String(md.get("species", md.get("crop_type", ""))),
			}
	return best


static func _is_flower_cell_protected(tile_map: IsleTileMapScript, cx: int, cz: int) -> bool:
	if tile_map.is_boundary_ridge(cx, cz) or tile_map.is_gatehouse_cell(cx, cz):
		return true
	if tile_map.is_plaza_curb_clearance_cell(cx, cz) or tile_map.is_building_doorway_or_apron_cell(cx, cz):
		return true
	if tile_map.is_bridge_cell(cx, cz) or not tile_map.get_ramp_at(cx, cz).is_empty() or tile_map.has_low_voxel_block_in_cell(cx, cz):
		return true
	return false


static func _build_building_block_mask(tile_map: IsleTileMapScript) -> Dictionary:
	var mask: Dictionary = {}
	for pv in tile_map.placements.values():
		if not (pv is Dictionary):
			continue
		var p := pv as Dictionary
		var pk := String(p.get("kind", ""))
		if IsleTileMapScript.is_building_placement_kind(pk) or pk == "construction_site" or IsleBuildingSitesScript.BUILDING_KINDS.has(pk):
			var bx := int(p.get("cx", 0))
			var bz := int(p.get("cz", 0))
			var bw := maxi(1, int(p.get("w", 1)))
			var bh := maxi(1, int(p.get("h", 1))) + 2
			for dz in range(bh):
				var tz := bz + dz
				if tz < 0 or tz >= IsleTileMapScript.HEIGHT:
					continue
				for dx in range(bw):
					var tx := bx + dx
					if tx >= 0 and tx < IsleTileMapScript.WIDTH:
						mask[IsleTileMapScript.idx(tx, tz)] = true
	return mask


static func _can_spawn_offspring_at(tile_map: IsleTileMapScript, cx: int, cz: int, building_blocked: Variant = null) -> bool:
	if not tile_map.in_bounds(cx, cz):
		return false
	if tile_map.get_ground(cx, cz) != IsleTileMapScript.Ground.GRASS:
		return false
	if tile_map.get_path(cx, cz) != IsleTileMapScript.PathKind.NONE:
		return false
	if _is_flower_cell_protected(tile_map, cx, cz):
		return false
	if not tile_map.get_any_placement_at(cx, cz).is_empty():
		return false
	var po := tile_map.get_plaza_origin()
	if Rect2i(po.x - 1, po.y - 1, 10, 8).has_point(Vector2i(cx, cz)):
		return false
	if building_blocked is Dictionary:
		return not (building_blocked as Dictionary).has(IsleTileMapScript.idx(cx, cz))
	for pv in tile_map.placements.values():
		if pv is Dictionary:
			var p := pv as Dictionary
			var pk := String(p.get("kind", ""))
			if IsleTileMapScript.is_building_placement_kind(pk) or pk == "construction_site" or IsleBuildingSitesScript.BUILDING_KINDS.has(pk):
				if Rect2i(int(p.get("cx", 0)), int(p.get("cz", 0)), maxi(1, int(p.get("w", 1))), maxi(1, int(p.get("h", 1))) + 2).has_point(Vector2i(cx, cz)):
					return false
	return true


func mark_pollinated_at(
	cell: Vector2i,
	tile_map: IsleTileMapScript,
	is_guest_or_tour: bool = false
) -> Dictionary:
	## G9 pollinator hook: sets `pollinated_today = true` (+10% breed chance clamped inside mini(95, ...)).
	## Strictly skipped on sterile Gold Roses, Lily-of-the-Valley, contained planters, and guest/tour modes!
	if is_guest_or_tour:
		return {"ok": false, "reason": "guest_or_tour_blocked"}
	if tile_map == null or tile_map.write_fence:
		return {"ok": false, "reason": "map_unavailable"}
	if not tile_map.in_bounds(cell.x, cell.y):
		return {"ok": false, "reason": "out_of_bounds"}
	var gp := tile_map.get_ground_placement_at(cell.x, cell.y)
	if gp.is_empty() or String(gp.get("kind", "")) != "flower":
		return {"ok": false, "reason": "no_flower"}
	if String(gp.get("item_id", "")) == "flower_lily_of_valley":
		return {"ok": false, "reason": "sterile_flower"}
	var md_pre: Dictionary = (gp.get("meta", {}) as Dictionary) if (gp.get("meta") is Dictionary) else {}
	if bool(md_pre.get("sterile", false)) or bool(md_pre.get("gold_rose", false)) or bool(md_pre.get("sterile_gold", false)) or String(md_pre.get("color", "")) == "gold":
		return {"ok": false, "reason": "sterile_flower"}
	if is_contained_flower(md_pre):
		return {"ok": false, "reason": "contained_flower"}
	if bool(md_pre.get("wilted", false)):
		return {"ok": false, "reason": "wilted_flower"}
	var pid := String(gp.get("id", ""))
	if bool(md_pre.get("pollinated_today", false)):
		return {"ok": true, "already_pollinated": true, "cell": cell, "placement_id": pid}
	var upd := gp.duplicate(true)
	var md: Dictionary = md_pre.duplicate(true)
	md["pollinated_today"] = true
	upd["meta"] = md
	if not tile_map.update_placement(pid, upd):
		return {"ok": false, "reason": "update_failed"}
	return {"ok": true, "already_pollinated": false, "cell": cell, "placement_id": pid}


static func compute_breed_chance_pct(pity_days: int, visitor_water_count: int, pollinated_today: bool = false) -> int:
	var p_base := mini(90, 5 + 5 * clampi(pity_days, 0, 20))
	var v_bonus := VISITOR_BONUS_PCT[clampi(visitor_water_count, 0, 5)]
	var poll_bonus := POLLINATOR_BONUS_PCT if pollinated_today else 0
	return mini(95, p_base + v_bonus + poll_bonus)


func on_day_rollover(
	tile_map: IsleTileMapScript,
	db: IsleContentDBScript,
	world_seed: int,
	dk: int,
	is_forward_hw: bool,
	rained_yesterday: bool,
	raining_today: bool,
	is_beautiful: bool,
	season_id: String = ""
) -> Dictionary:
	if tile_map == null or db == null or tile_map.write_fence:
		return {"bred": 0, "grown": 0, "wild_clumped": 0, "wilted": 0, "lush": 0, "touched_acres": []}
	if not bootstrapped:
		backfill_legacy_flowers(tile_map, db)

	var touched: Dictionary = {}
	var grown := 0
	var bred := 0
	var wild_clumped := 0
	var wilted_n := 0
	var lush_n := 0

	# Collect all flower placements deterministically ordered by (cz, cx, id)
	var all_flowers: Array[Dictionary] = []
	var flower_by_cell: Dictionary = {}
	for pid_v in tile_map.placements.keys():
		var pid := String(pid_v)
		var p := tile_map.placements[pid] as Dictionary
		if String(p.get("kind", "")) != "flower":
			continue
		all_flowers.append(p)
		flower_by_cell[Vector2i(int(p.get("cx", 0)), int(p.get("cz", 0)))] = pid

	all_flowers.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var az := int(a.get("cz", 0)); var bz := int(b.get("cz", 0))
		if az != bz: return az < bz
		var ax := int(a.get("cx", 0)); var bx := int(b.get("cx", 0))
		if ax != bx: return ax < bx
		return String(a.get("id", "")) < String(b.get("id", ""))
	)

	var total_flowers := all_flowers.size()
	var building_blocked := _build_building_block_mask(tile_map)
	var newly_spawned_pids: Dictionary = {}

	# 1. Advance immature flowers (stage 1 -> 2 -> 3) & collect eligible watered adults for breeding
	var eligible_pids: Array[String] = []
	for fp in all_flowers:
		var pid := String(fp.get("id", ""))
		if String(fp.get("item_id", "")) == "flower_lily_of_valley":
			continue
		var md: Dictionary = (fp.get("meta", {}) as Dictionary).duplicate(true) if (fp.get("meta") is Dictionary) else {}
		if bool(md.get("sterile", false)):
			continue
		var stg := int(md.get("stage", 3))
		if stg < 3:
			if is_forward_hw:
				var upd := fp.duplicate(true)
				md["stage"] = mini(3, stg + 1)
				upd["meta"] = md
				tile_map.update_placement(pid, upd)
				grown += 1
				touched[IsleTileMapScript.cell_to_acre(int(fp.get("cx", 0)), int(fp.get("cz", 0)))] = true
			continue
		# Gold roses are STRICTLY sterile (Gold x Gold NEVER breeds Gold!)
		if bool(md.get("gold_rose", false)) or bool(md.get("sterile_gold", false)) or String(md.get("color", "")) == "gold":
			continue
		# Planter/pot contained flowers NEVER spread outside their container!
		if is_contained_flower(md):
			continue
		var was_watered := bool(md.get("watered_today", false)) or rained_yesterday or is_beautiful
		if is_forward_hw and was_watered and not bool(md.get("wilted", false)):
			eligible_pids.append(pid)

	# 2. Deterministic Fisher-Yates breeding pass (strictly capped at MAX_ISLAND_FLOWERS=300 & MAX_DAILY_NEW_FLOWERS=15)
	if is_forward_hw and not eligible_pids.is_empty() and total_flowers < MAX_ISLAND_FLOWERS:
		var rng := IsleRngScript.for_stream(world_seed, "flower_breed", dk)
		for i in range(eligible_pids.size() - 1, 0, -1):
			var j := rng.randi_range(0, i)
			var tmp := eligible_pids[i]
			eligible_pids[i] = eligible_pids[j]
			eligible_pids[j] = tmp

		var paired: Dictionary = {}
		for pid_a in eligible_pids:
			if bred >= MAX_DAILY_NEW_FLOWERS or total_flowers >= MAX_ISLAND_FLOWERS:
				break
			if paired.has(pid_a) or not tile_map.placements.has(pid_a):
				continue
			var pa := (tile_map.placements[pid_a] as Dictionary).duplicate(true)
			var mda: Dictionary = (pa.get("meta", {}) as Dictionary).duplicate(true) if (pa.get("meta") is Dictionary) else {}
			var sp := String(mda.get("species", "rose"))
			if not db.flower_species.has(sp):
				continue
			var sp_def := db.flower_species[sp] as Dictionary
			var loci := int(sp_def.get("loci", 3))
			var ca := Vector2i(int(pa.get("cx", 0)), int(pa.get("cz", 0)))

			# Scan 8-neighborhood for unpaired same-species stage==3 non-gold partners (watered preferred!)
			var watered_partners: Array[String] = []
			var dry_partners: Array[String] = []
			for dz in range(-1, 2):
				for dx in range(-1, 2):
					if dx == 0 and dz == 0:
						continue
					var nc := Vector2i(ca.x + dx, ca.y + dz)
					if not flower_by_cell.has(nc):
						continue
					var pid_b := String(flower_by_cell[nc])
					if pid_b == pid_a or paired.has(pid_b) or not tile_map.placements.has(pid_b):
						continue
					var pb := tile_map.placements[pid_b] as Dictionary
					if String(pb.get("item_id", "")) == "flower_lily_of_valley":
						continue
					var mdb: Dictionary = (pb.get("meta", {}) as Dictionary) if (pb.get("meta") is Dictionary) else {}
					if bool(mdb.get("sterile", false)) or bool(mdb.get("gold_rose", false)) or bool(mdb.get("sterile_gold", false)) or String(mdb.get("color", "")) == "gold" or is_contained_flower(mdb) or bool(mdb.get("wilted", false)):
						continue
					if int(mdb.get("stage", 0)) < 3 or String(mdb.get("species", "")) != sp:
						continue
					if bool(mdb.get("watered_today", false)) or rained_yesterday or is_beautiful:
						watered_partners.append(pid_b)
					else:
						dry_partners.append(pid_b)

			var partner_pool := watered_partners if not watered_partners.is_empty() else dry_partners
			var partner_was_watered := not watered_partners.is_empty()
			var pid_b_sel := ""
			if not partner_pool.is_empty():
				pid_b_sel = partner_pool[rng.randi_range(0, partner_pool.size() - 1)]

			var p_a := compute_breed_chance_pct(int(mda.get("pity_days", 0)), int(mda.get("visitor_water_count", 0)), bool(mda.get("pollinated_today", false)))
			var eco_bonus := (10 if is_flower_in_season(sp, season_id) else 0) + (15 if bool(mda.get("mulched", false)) else 0)
			var chance := mini(95, p_a + eco_bonus)
			var mdb_sel: Dictionary = {}
			var cb := Vector2i(-1, -1)
			if not pid_b_sel.is_empty():
				paired[pid_a] = true
				paired[pid_b_sel] = true
				var pb_d := tile_map.placements[pid_b_sel] as Dictionary
				mdb_sel = (pb_d.get("meta", {}) as Dictionary).duplicate(true) if (pb_d.get("meta") is Dictionary) else {}
				cb = Vector2i(int(pb_d.get("cx", 0)), int(pb_d.get("cz", 0)))
				if partner_was_watered:
					var p_b := compute_breed_chance_pct(int(mdb_sel.get("pity_days", 0)), int(mdb_sel.get("visitor_water_count", 0)), bool(mdb_sel.get("pollinated_today", false)))
					var eco_b := (10 if is_flower_in_season(sp, season_id) else 0) + (15 if bool(mdb_sel.get("mulched", false)) else 0)
					chance = mini(95, maxi(p_a + eco_bonus, p_b + eco_b))
			else:
				paired[pid_a] = true

			# Collect union of empty 8-neighborhood spawn tiles (O(1) prebuilt building mask!)
			var free_spots: Array[Vector2i] = []
			var seen_spots: Dictionary = {}
			var parents_c: Array[Vector2i] = [ca]
			if cb.x >= 0:
				parents_c.append(cb)
			for pc in parents_c:
				for dz2 in range(-1, 2):
					for dx2 in range(-1, 2):
						if dx2 == 0 and dz2 == 0:
							continue
						var sc := Vector2i(pc.x + dx2, pc.y + dz2)
						if not seen_spots.has(sc) and _can_spawn_offspring_at(tile_map, sc.x, sc.y, building_blocked):
							seen_spots[sc] = true
							free_spots.append(sc)

			var rolled_hit := (not free_spots.is_empty()) and (rng.randi_range(1, 100) <= chance)
			if rolled_hit:
				var spot := free_spots[rng.randi_range(0, free_spots.size() - 1)]
				var gold_trigger := false
				if sp == "rose" and String(mda.get("color", "")) == "black" and bool(mda.get("gold_primed", false)):
					if rng.randi_range(0, 1) == 1:
						gold_trigger = true
					mda["gold_primed"] = false
				elif not pid_b_sel.is_empty() and sp == "rose" and String(mdb_sel.get("color", "")) == "black" and bool(mdb_sel.get("gold_primed", false)):
					if rng.randi_range(0, 1) == 1:
						gold_trigger = true
					mdb_sel["gold_primed"] = false

				var child_g := 0
				var child_col := ""
				var child_md := {}
				if gold_trigger:
					child_g = pack_genes(2, 0, 0, 0)
					child_col = "gold"
					child_md = {
						"species": "rose", "color": "gold", "genes": child_g,
						"stage": 1, "watered_today": false, "waterers": [],
						"visitor_water_count": 0, "pity_days": 0,
						"gold_rose": true, "sterile_gold": true,
					}
				else:
					var ga := int(mda.get("genes", 0))
					if not pid_b_sel.is_empty():
						child_g = cross_genes(ga, int(mdb_sel.get("genes", 0)), loci, rng)
					else:
						child_g = ga # Asexual clone!
					child_col = resolve_phenotype(sp, child_g, db)
					child_md = {
						"species": sp, "color": child_col, "genes": child_g,
						"stage": 1, "watered_today": false, "waterers": [],
						"visitor_water_count": 0, "pity_days": 0,
					}
				var child_iid := "flower_%s_%s" % [sp, child_col]
				var child_pid := "flw_b%d_%d_%d" % [dk, spot.x, spot.y]
				if tile_map.add_placement({
					"id": child_pid, "kind": "flower", "item_id": child_iid,
					"cx": spot.x, "cz": spot.y, "w": 1, "h": 1, "blocking": false,
					"meta": child_md,
				}):
					bred += 1
					total_flowers += 1
					hybrids_bred_count += 1
					newly_spawned_pids[child_pid] = true
					discovered_flowers[child_iid] = true
					flower_by_cell[spot] = child_pid
					touched[IsleTileMapScript.cell_to_acre(spot.x, spot.y)] = true
					mda["pity_days"] = 0
					pa["meta"] = mda
					tile_map.update_placement(pid_a, pa)
					if not pid_b_sel.is_empty():
						var pb_u := (tile_map.placements[pid_b_sel] as Dictionary).duplicate(true)
						mdb_sel["pity_days"] = 0
						pb_u["meta"] = mdb_sel
						tile_map.update_placement(pid_b_sel, pb_u)
			else:
				mda["pity_days"] = mini(20, int(mda.get("pity_days", 0)) + 1)
				pa["meta"] = mda
				tile_map.update_placement(pid_a, pa)
				if not pid_b_sel.is_empty() and partner_was_watered:
					var pb_u2 := (tile_map.placements[pid_b_sel] as Dictionary).duplicate(true)
					mdb_sel["pity_days"] = mini(20, int(mdb_sel.get("pity_days", 0)) + 1)
					pb_u2["meta"] = mdb_sel
					tile_map.update_placement(pid_b_sel, pb_u2)

	# 2.5 Gentle natural wildflower clumping (only during real seasonal rollovers, NEVER breaks sterile Gold Roses or contained planters!)
	if is_forward_hw and not season_id.is_empty() and (rained_yesterday or season_id in ["spring", "summer"]) and total_flowers < MAX_ISLAND_FLOWERS and bred < MAX_DAILY_NEW_FLOWERS:
		var rng_cl := IsleRngScript.for_stream(world_seed, "wildflower_clump", dk)
		var clump_cap := 2 if rained_yesterday else 1
		var clump_cands: Array[Dictionary] = []
		for fp_c in all_flowers:
			if String(fp_c.get("item_id", "")) == "flower_lily_of_valley":
				continue
			var md_c: Dictionary = fp_c.get("meta", {}) as Dictionary if (fp_c.get("meta") is Dictionary) else {}
			if bool(md_c.get("sterile", false)) or bool(md_c.get("gold_rose", false)) or String(md_c.get("color", "")) == "gold" or is_contained_flower(md_c):
				continue
			if int(md_c.get("stage", 0)) >= 3 and not bool(md_c.get("wilted", false)):
				clump_cands.append(fp_c)
		if not clump_cands.is_empty():
			for _ci in range(mini(clump_cap, clump_cands.size())):
				if bred >= MAX_DAILY_NEW_FLOWERS or total_flowers >= MAX_ISLAND_FLOWERS:
					break
				var pick_c := clump_cands[rng_cl.randi_range(0, clump_cands.size() - 1)]
				var mc_d := pick_c.get("meta", {}) as Dictionary
				var sp_c := String(mc_d.get("species", ""))
				if not VALID_SPECIES.has(sp_c) or not mc_d.has("genes"):
					continue
				if not is_flower_in_season(sp_c, season_id) and not rained_yesterday:
					continue
				var base_x := int(pick_c.get("cx", 0))
				var base_z := int(pick_c.get("cz", 0))
				var c_spots: Array[Vector2i] = []
				for d_cl: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
					var nx_c := base_x + d_cl.x
					var nz_c := base_z + d_cl.y
					if _can_spawn_offspring_at(tile_map, nx_c, nz_c, building_blocked):
						c_spots.append(Vector2i(nx_c, nz_c))
				if c_spots.is_empty() or rng_cl.randi_range(1, 100) > (35 if rained_yesterday else 20):
					continue
				var sc_c := c_spots[rng_cl.randi_range(0, c_spots.size() - 1)]
				var cg_c := int(mc_d.get("genes", 0))
				var col_c := resolve_phenotype(sp_c, cg_c, db)
				var iid_c := "flower_%s_%s" % [sp_c, col_c]
				var pid_c := "flw_w%d_%d_%d" % [dk, sc_c.x, sc_c.y]
				if tile_map.add_placement({
					"id": pid_c, "kind": "flower", "item_id": iid_c,
					"cx": sc_c.x, "cz": sc_c.y, "w": 1, "h": 1, "blocking": false,
					"meta": {
						"species": sp_c, "color": col_c, "genes": cg_c,
						"stage": 1, "watered_today": false, "waterers": [],
						"visitor_water_count": 0, "pity_days": 0, "dry_days": 0,
						"wilted": false, "lush": is_flower_in_season(sp_c, season_id),
					},
				}):
					bred += 1
					wild_clumped += 1
					total_flowers += 1
					newly_spawned_pids[pid_c] = true
					discovered_flowers[iid_c] = true
					touched[IsleTileMapScript.cell_to_acre(sc_c.x, sc_c.y)] = true

	# 3. Reset new-day watering flags, gentle wilting (never dies!) & seasonal lushness AFTER breeding!
	# Skip dry_days increment on newborn seedlings so they never wilt after 1 day!
	var auto_wet := is_beautiful or raining_today
	for pid_r_v in tile_map.placements.keys():
		var pid_r := String(pid_r_v)
		var pr := tile_map.placements[pid_r] as Dictionary
		if String(pr.get("kind", "")) != "flower":
			continue
		if String(pr.get("item_id", "")) == "flower_lily_of_valley":
			continue
		var mdr: Dictionary = (pr.get("meta", {}) as Dictionary).duplicate(true) if (pr.get("meta") is Dictionary) else {}
		if bool(mdr.get("sterile", false)):
			continue
		var is_newborn := newly_spawned_pids.has(pid_r)
		var was_w := bool(mdr.get("watered_today", false)) or rained_yesterday or is_beautiful
		var was_m := bool(mdr.get("mulched", false))
		var dry_f := 0 if is_newborn else clampi(int(mdr.get("dry_days", 0)), 0, 7)
		if not is_newborn:
			if is_forward_hw:
				if was_w or auto_wet:
					dry_f = 0
				else:
					dry_f = mini(7, dry_f + 1)
			elif auto_wet:
				dry_f = 0
		var is_wilt_f := (not is_newborn) and (dry_f >= 2) and (not auto_wet)
		var sp_r := String(mdr.get("species", ""))
		var is_lush_f := (not is_wilt_f) and (is_flower_in_season(sp_r, season_id) or was_m)
		if bool(mdr.get("wilted", false)) != is_wilt_f or bool(mdr.get("lush", false)) != is_lush_f:
			touched[IsleTileMapScript.cell_to_acre(int(pr.get("cx", 0)), int(pr.get("cz", 0)))] = true
		mdr["dry_days"] = dry_f
		mdr["wilted"] = is_wilt_f
		mdr["lush"] = is_lush_f
		mdr["mulched"] = false
		if mdr.has("pollinated_today"):
			mdr.erase("pollinated_today")
		if is_wilt_f:
			wilted_n += 1
		if is_lush_f:
			lush_n += 1
		mdr["watered_today"] = auto_wet
		mdr["waterers"] = []
		mdr["visitor_water_count"] = 0
		var pr_u := pr.duplicate(true)
		pr_u["meta"] = mdr
		tile_map.update_placement(pid_r, pr_u)

	var out_ac: Array[Vector2i] = []
	for ak in touched.keys():
		out_ac.append(ak as Vector2i)
	return {"bred": bred, "grown": grown, "wild_clumped": wild_clumped, "wilted": wilted_n, "lush": lush_n, "touched_acres": out_ac}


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


func validate_state(tile_map: IsleTileMapScript = null, db: IsleContentDBScript = null) -> Array[String]:
	var errs: Array[String] = _import_errors.duplicate()
	if hybrids_bred_count < 0:
		errs.append("negative_hybrids_bred")
	if tile_map != null:
		for pv in tile_map.placements.values():
			if not (pv is Dictionary):
				continue
			var p := pv as Dictionary
			if String(p.get("kind", "")) != "flower":
				continue
			var pid_s := String(p.get("id", ""))
			var iid_s := String(p.get("item_id", ""))
			var md: Dictionary = (p.get("meta", {}) as Dictionary) if (p.get("meta") is Dictionary) else {}
			# Strict stage validation on ALL flowers (incl. Lily-of-the-Valley)
			if md.has("stage"):
				var raw_st: Variant = md["stage"]
				var st_i := -1
				if raw_st is int:
					st_i = int(raw_st)
				elif raw_st is float and not is_nan(float(raw_st)) and not is_inf(float(raw_st)) and float(raw_st) == floor(float(raw_st)):
					st_i = int(raw_st)
				if st_i < 0 or st_i > 3:
					errs.append("invalid_flower_stage_%s" % pid_s)
			if iid_s == "flower_lily_of_valley":
				continue
			if bool(md.get("sterile", false)):
				errs.append("unexpected_sterile_flag_%s" % pid_s)
				continue
			var sp := String(md.get("species", ""))
			if bootstrapped and not md.has("genes"):
				errs.append("missing_flower_genes_%s" % pid_s)
				continue
			if not md.has("genes"):
				continue
			if not VALID_SPECIES.has(sp):
				errs.append("invalid_flower_species_%s" % pid_s)
				continue
			var loci := 4 if sp == "rose" else 3
			if db != null and db.flower_species.has(sp):
				loci = int((db.flower_species[sp] as Dictionary).get("loci", loci))
			var raw_g: Variant = md["genes"]
			var gv := -1
			if raw_g is int:
				gv = int(raw_g)
			elif raw_g is float and not is_nan(float(raw_g)) and not is_inf(float(raw_g)) and float(raw_g) == floor(float(raw_g)):
				gv = int(raw_g)
			if not is_valid_genes_u8(gv, loci):
				errs.append("invalid_flower_genes_%s" % pid_s)
				continue
			var col_s := String(md.get("color", ""))
			var is_gold_m := (col_s == "gold") or bool(md.get("gold_rose", false)) or bool(md.get("sterile_gold", false))
			if is_gold_m:
				if sp != "rose" or col_s != "gold" or not bool(md.get("gold_rose", false)) or not bool(md.get("sterile_gold", false)):
					errs.append("invalid_gold_rose_meta_%s" % pid_s)
				if bool(md.get("pollinated_today", false)):
					errs.append("gold_rose_pollinated_%s" % pid_s)
			elif db != null:
				var exp_col := resolve_phenotype(sp, gv, db)
				if col_s != exp_col:
					errs.append("flower_phenotype_mismatch_%s" % pid_s)
			if md.has("pollinated_today") and typeof(md["pollinated_today"]) != TYPE_BOOL:
				errs.append("invalid_flower_pollinated_type_%s" % pid_s)
			var exp_iid := "flower_%s_%s" % [sp, col_s]
			var def_s := String(p.get("def_id", "")).strip_edges()
			var seed_s := String(p.get("seed_id", "")).strip_edges()
			var exp_seed := "seed_%s_%s" % [sp, col_s]
			if not iid_s.is_empty() and iid_s != exp_iid:
				errs.append("flower_item_id_mismatch_%s" % pid_s)
			if not def_s.is_empty() and def_s != exp_iid:
				errs.append("flower_def_id_mismatch_%s" % pid_s)
			if not seed_s.is_empty() and seed_s != exp_seed:
				errs.append("flower_seed_id_mismatch_%s" % pid_s)
			if iid_s.is_empty() and def_s.is_empty() and seed_s.is_empty():
				errs.append("missing_flower_item_id_%s" % pid_s)
			var raw_vwc: Variant = md.get("visitor_water_count", 0)
			var vwc := -1
			if raw_vwc is int:
				vwc = int(raw_vwc)
			elif raw_vwc is float and not is_nan(float(raw_vwc)) and not is_inf(float(raw_vwc)) and float(raw_vwc) == floor(float(raw_vwc)):
				vwc = int(raw_vwc)
			if vwc < 0 or vwc > 5:
				errs.append("invalid_visitor_water_count_%s" % pid_s)
			if md.has("waterers"):
				if not (md["waterers"] is Array):
					errs.append("invalid_flower_waterers_type_%s" % pid_s)
				else:
					var w_arr := md["waterers"] as Array
					if w_arr.size() > 5 or (vwc >= 0 and vwc != w_arr.size()):
						errs.append("flower_waterers_count_mismatch_%s" % pid_s)
					var seen_w: Dictionary = {}
					for wv in w_arr:
						if typeof(wv) != TYPE_STRING or String(wv).strip_edges().is_empty():
							errs.append("invalid_flower_waterer_entry_%s" % pid_s)
							break
						var wk := String(wv).strip_edges().to_lower()
						if seen_w.has(wk):
							errs.append("duplicate_flower_waterer_%s" % pid_s)
							break
						seen_w[wk] = true
			elif vwc > 0:
				errs.append("missing_flower_waterers_%s" % pid_s)
	return errs


func to_dict() -> Dictionary:
	return {
		"bootstrapped": bootstrapped,
		"hybrids_bred_count": hybrids_bred_count,
		"discovered_flowers": discovered_flowers.duplicate(true),
	}


func from_dict(d: Dictionary) -> void:
	reset_fresh()
	if d.is_empty():
		return
	bootstrapped = bool(d.get("bootstrapped", false))
	hybrids_bred_count = _read_strict_int(d, "hybrids_bred_count", 0)
	var df_v: Variant = d.get("discovered_flowers", {})
	if df_v is Dictionary:
		for fk in (df_v as Dictionary).keys():
			if bool((df_v as Dictionary)[fk]):
				discovered_flowers[String(fk)] = true
	else:
		_import_errors.append("invalid_discovered_flowers_type")
