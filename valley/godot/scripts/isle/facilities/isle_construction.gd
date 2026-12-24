extends RefCounted
class_name IsleConstruction
## Public Works Engine: 5 Walkable 3D Bridges & 4 Walkable 3D Inclines (module "construction").
## Opus M4 Invariants:
##   - Max 10 bridges + max 10 inclines, 1 active donation project at a time
##   - Original "木工募捐桩" donation post (ZERO Nintendo names!)
##   - Bridge direction canonicalized ("east"/"south"), span clamped 2..5, all span cells freshwater,
##     both anchor pairs same-height walkable unblocked land!
##   - Incline validates exact 2-wide x 2-deep cliff transition connecting lv <-> lv+1 along dir!
##   - Completion inside 05:00 rollover re-validates, removes construction_site, writes bridge/ramps,
##     and returns every touched acre so chunks & IsleTileNav patch atomically!

const IsleTileMapScript = preload("res://scripts/isle/world/isle_tile_map.gd")
const IsleContentDBScript = preload("res://scripts/isle/core/isle_content_db.gd")
const IsleWalletScript = preload("res://scripts/isle/player/isle_wallet.gd")
const IsleNookMilesScript = preload("res://scripts/isle/meta/isle_nook_miles.gd")

const MAX_BRIDGES: int = 10
const MAX_INCLINES: int = 10
const DEMOLISH_FEE: int = 10000

# active_project: {} or {id, kind:"bridge"|"incline", style, cx, cz, dir, span, cost, donated, site_pid}
var active_project: Dictionary = {}
var built_bridges: Array[Dictionary] = [] # [{id, style, cx, cz, dir, span}]
var built_inclines: Array[Dictionary] = [] # [{id, style, cx, cz, dir, cells:[[x,z]...]}]
var _proj_seq: int = 0
var _import_errors: Array[String] = []


func reset_fresh(_seed: int = 0) -> void:
	active_project = {}
	built_bridges.clear()
	built_inclines.clear()
	_proj_seq = 0
	_import_errors.clear()


static func canonical_bridge_dir(dir: String) -> String:
	return "east" if (dir == "east" or dir == "west") else "south"


static func validate_bridge_site(tile_map: IsleTileMapScript, cx: int, cz: int, dir: String, span: int) -> Dictionary:
	if tile_map == null:
		return {"ok": false, "reason": "no_map"}
	var c_dir := canonical_bridge_dir(dir)
	var c_span := clampi(span, 2, 5)
	var dx := 1 if c_dir == "east" else 0
	var dz := 1 if c_dir == "south" else 0
	var sx := 0 if dx != 0 else 1
	var sz := 1 if dx != 0 else 0

	# 1. Both bank anchor pairs (at i=-1 and i=c_span) must be same-height, walkable, unblocked land!
	var anchor_lv := -1
	var anchors: Array[Vector2i] = []
	for end_i: int in [-1, c_span]:
		for side in range(2):
			var ax := cx + dx * end_i + sx * side
			var az := cz + dz * end_i + sz * side
			if not tile_map.in_bounds(ax, az):
				return {"ok": false, "reason": "anchor_oob"}
			if not tile_map.get_walkable_land(ax, az) or tile_map.is_bridge_cell(ax, az) or not tile_map.get_ramp_at(ax, az).is_empty() or not tile_map.get_any_placement_at(ax, az).is_empty():
				return {"ok": false, "reason": "anchor_not_walkable_land"}
			var lv := tile_map.get_height(ax, az)
			if lv < 1:
				return {"ok": false, "reason": "anchor_too_low"}
			if anchor_lv < 0:
				anchor_lv = lv
			elif lv != anchor_lv:
				return {"ok": false, "reason": "anchor_height_mismatch"}
			anchors.append(Vector2i(ax, az))

	# 2. All 2 x c_span bridge cells must be freshwater (RIVER or POND), unbridged, same base height!
	var span_cells: Array[Vector2i] = []
	for i in range(c_span):
		for side in range(2):
			var bx := cx + dx * i + sx * side
			var bz := cz + dz * i + sz * side
			if not tile_map.in_bounds(bx, bz):
				return {"ok": false, "reason": "span_oob"}
			var g := tile_map.get_ground(bx, bz)
			if g != IsleTileMapScript.Ground.RIVER and g != IsleTileMapScript.Ground.POND:
				return {"ok": false, "reason": "span_must_be_water"}
			if tile_map.get_height(bx, bz) != anchor_lv:
				return {"ok": false, "reason": "span_height_mismatch"}
			if tile_map.is_bridge_cell(bx, bz) or not tile_map.get_any_placement_at(bx, bz).is_empty():
				return {"ok": false, "reason": "span_occupied"}
			span_cells.append(Vector2i(bx, bz))

	return {"ok": true, "dir": c_dir, "span": c_span, "anchor_lv": anchor_lv, "anchors": anchors, "span_cells": span_cells}


static func validate_incline_site(tile_map: IsleTileMapScript, cx: int, cz: int, dir: String) -> Dictionary:
	## Validates a 2-tile-wide incline ascending in `dir` ("north"=-Z, "south"=+Z, "east"=+X, "west"=-X):
	##   Ramp cells (cx,cz) & side-neighbor are at lower height `lv` (1 or 2), climbing into upper cliff at `lv+1`!
	if tile_map == null or not (dir in ["north", "south", "east", "west"]):
		return {"ok": false, "reason": "bad_dir"}
	var step := Vector2i(0, -1) if dir == "north" else (Vector2i(0, 1) if dir == "south" else (Vector2i(1, 0) if dir == "east" else Vector2i(-1, 0)))
	var side_v := Vector2i(1, 0) if (dir == "north" or dir == "south") else Vector2i(0, 1)
	var low_lv := -1
	var ramp_cells: Array[Vector2i] = []
	var landing_cells: Array[Vector2i] = []
	for s in range(2):
		var rc := Vector2i(cx + side_v.x * s, cz + side_v.y * s)
		var foot := rc - step
		var top := rc + step
		for c_chk in [rc, foot, top]:
			if not tile_map.in_bounds(c_chk.x, c_chk.y):
				return {"ok": false, "reason": "incline_oob"}
			if tile_map.is_water_cell(c_chk.x, c_chk.y) or tile_map.is_bridge_cell(c_chk.x, c_chk.y):
				return {"ok": false, "reason": "incline_blocked_water"}
		if not tile_map.get_ramp_at(rc.x, rc.y).is_empty() or not tile_map.get_any_placement_at(rc.x, rc.y).is_empty():
			return {"ok": false, "reason": "incline_occupied"}
		var h_rc := tile_map.get_height(rc.x, rc.y)
		var h_foot := tile_map.get_height(foot.x, foot.y)
		var h_top := tile_map.get_height(top.x, top.y)
		if h_rc < 1 or h_foot != h_rc or h_top != h_rc + 1:
			return {"ok": false, "reason": "incline_height_mismatch"}
		if not tile_map.get_walkable_land(foot.x, foot.y) or not tile_map.get_walkable_land(top.x, top.y) or not tile_map.get_any_placement_at(foot.x, foot.y).is_empty() or not tile_map.get_any_placement_at(top.x, top.y).is_empty():
			return {"ok": false, "reason": "incline_ends_blocked"}
		if low_lv < 0:
			low_lv = h_rc
		elif h_rc != low_lv:
			return {"ok": false, "reason": "incline_uneven"}
		ramp_cells.append(rc)
		landing_cells.append(foot)
		landing_cells.append(top)
	return {"ok": true, "dir": dir, "low_lv": low_lv, "cells": ramp_cells, "landing_cells": landing_cells}


func get_total_bridge_count(tile_map: IsleTileMapScript) -> int:
	if tile_map != null:
		return maxi(built_bridges.size(), tile_map.bridges.size())
	return built_bridges.size()


func start_bridge_project(style_id: String, cx: int, cz: int, dir: String, span: int, tile_map: IsleTileMapScript, db: IsleContentDBScript) -> Dictionary:
	if not active_project.is_empty():
		return {"ok": false, "reason": "project_already_active"}
	if get_total_bridge_count(tile_map) >= MAX_BRIDGES:
		return {"ok": false, "reason": "max_bridges_reached"}
	var def := db.get_bridge_def(style_id) if db != null else {}
	if def.is_empty():
		return {"ok": false, "reason": "unknown_bridge_style"}
	var chk := validate_bridge_site(tile_map, cx, cz, dir, span)
	if not bool(chk.get("ok", false)):
		return chk
	_proj_seq += 1
	var pid := "bridge_%03d" % _proj_seq
	var site_pid := "site_%s" % pid
	var c_dir := String(chk["dir"])
	var c_span := int(chk["span"])
	# Reserve FULL bridge construction zone (both bank anchors + span!) with our original 木工募捐桩!
	var anchors: Array = chk["anchors"] as Array
	var post_c: Vector2i = anchors[0] as Vector2i
	var site_pids: Array[String] = []
	var placed_ok := tile_map.add_placement({
		"id": site_pid,
		"kind": "construction_site",
		"project_id": pid,
		"project_kind": "bridge",
		"style": style_id,
		"cx": post_c.x,
		"cz": post_c.y,
		"w": 1,
		"h": 1,
		"blocking": true,
	})
	if not placed_ok:
		return {"ok": false, "reason": "site_reserve_failed"}
	site_pids.append(site_pid)
	var extra_cells: Array = []
	for ai in range(1, anchors.size()):
		extra_cells.append(anchors[ai])
	for sc in (chk["span_cells"] as Array):
		extra_cells.append(sc)
	for ei in range(extra_cells.size()):
		var ec: Vector2i = extra_cells[ei] as Vector2i
		var rpid := "%s_r%d" % [site_pid, ei]
		if not tile_map.add_placement({
			"id": rpid,
			"kind": "construction_site",
			"project_id": pid,
			"project_kind": "bridge",
			"reserve_marker": true,
			"cx": ec.x,
			"cz": ec.y,
			"w": 1,
			"h": 1,
			"blocking": true,
		}):
			for cleanup_id in site_pids:
				tile_map.remove_placement(cleanup_id)
			return {"ok": false, "reason": "site_reserve_failed"}
		site_pids.append(rpid)
	active_project = {
		"id": pid,
		"kind": "bridge",
		"style": style_id,
		"cx": cx,
		"cz": cz,
		"dir": c_dir,
		"span": c_span,
		"cost": int(def.get("cost", 98000)),
		"donated": 0,
		"site_pid": site_pid,
		"site_pids": site_pids,
		"post_cell": [post_c.x, post_c.y],
	}
	return {"ok": true, "project": active_project.duplicate(true)}


func start_incline_project(style_id: String, cx: int, cz: int, dir: String, tile_map: IsleTileMapScript, db: IsleContentDBScript) -> Dictionary:
	if not active_project.is_empty():
		return {"ok": false, "reason": "project_already_active"}
	if built_inclines.size() >= MAX_INCLINES:
		return {"ok": false, "reason": "max_inclines_reached"}
	var def := db.get_incline_def(style_id) if db != null else {}
	if def.is_empty():
		return {"ok": false, "reason": "unknown_incline_style"}
	var chk := validate_incline_site(tile_map, cx, cz, dir)
	if not bool(chk.get("ok", false)):
		return chk
	_proj_seq += 1
	var pid := "incline_%03d" % _proj_seq
	var site_pid := "site_%s" % pid
	var cells_r: Array = chk["cells"] as Array
	var landing_r: Array = chk.get("landing_cells", []) as Array
	var all_reserve: Array = []
	for c0 in cells_r:
		all_reserve.append(c0)
	for c1 in landing_r:
		all_reserve.append(c1)
	var site_pids: Array[String] = []
	for ci in range(all_reserve.size()):
		var rc: Vector2i = all_reserve[ci] as Vector2i
		var rpid := site_pid if ci == 0 else ("%s_r%d" % [site_pid, ci])
		if not tile_map.add_placement({
			"id": rpid,
			"kind": "construction_site",
			"project_id": pid,
			"project_kind": "incline",
			"style": style_id,
			"reserve_marker": ci > 0,
			"cx": rc.x,
			"cz": rc.y,
			"w": 1,
			"h": 1,
			"blocking": true,
		}):
			for cleanup_id in site_pids:
				tile_map.remove_placement(cleanup_id)
			return {"ok": false, "reason": "site_reserve_failed"}
		site_pids.append(rpid)
	active_project = {
		"id": pid,
		"kind": "incline",
		"style": style_id,
		"cx": cx,
		"cz": cz,
		"dir": dir,
		"span": 2,
		"cost": int(def.get("cost", 98000)),
		"donated": 0,
		"site_pid": site_pid,
		"site_pids": site_pids,
		"post_cell": [cx, cz],
	}
	return {"ok": true, "project": active_project.duplicate(true)}


func donate_to_project(amount: int, wallet: IsleWalletScript, nook_miles: IsleNookMilesScript = null) -> Dictionary:
	if active_project.is_empty() or wallet == null:
		return {"ok": false, "reason": "no_active_project"}
	if amount <= 0:
		return {"ok": false, "reason": "invalid_amount"}
	var cost := int(active_project.get("cost", 98000))
	var don := int(active_project.get("donated", 0))
	var remain := maxi(0, cost - don)
	if remain <= 0:
		return {"ok": false, "reason": "already_funded"}
	var pay := mini(amount, remain)
	if not wallet.spend_any(pay):
		return {"ok": false, "reason": "insufficient_bells"}
	active_project["donated"] = don + pay
	var funded := int(active_project["donated"]) >= cost
	if funded and nook_miles != null:
		nook_miles.record_stat("public_works_funded", 1)
	return {"ok": true, "paid": pay, "donated": int(active_project["donated"]), "cost": cost, "remaining": maxi(0, cost - int(active_project["donated"])), "funded": funded}


func _remove_project_site_markers(tile_map: IsleTileMapScript, proj: Dictionary) -> Array[Dictionary]:
	var removed: Array[Dictionary] = []
	if tile_map == null:
		return removed
	var pids_v: Variant = proj.get("site_pids", [])
	var pids: Array = (pids_v as Array) if (pids_v is Array) else []
	if pids.is_empty():
		var spid := String(proj.get("site_pid", ""))
		if not spid.is_empty():
			pids = [spid]
	for p_v in pids:
		var sp := String(p_v)
		if not sp.is_empty():
			var old := tile_map.remove_placement(sp)
			if not old.is_empty():
				removed.append(old)
	return removed


func cancel_active_project(tile_map: IsleTileMapScript) -> Dictionary:
	if active_project.is_empty():
		return {"ok": false, "reason": "no_active_project"}
	if int(active_project.get("donated", 0)) >= int(active_project.get("cost", 1)):
		return {"ok": false, "reason": "already_funded"}
	if tile_map == null:
		return {"ok": false, "reason": "missing_tile_map"}
	if tile_map.write_fence:
		return {"ok": false, "reason": "map_write_fenced"}
	var expected_v: Variant = active_project.get("site_pids", [])
	var expected_pids: Array = (expected_v as Array) if (expected_v is Array) else []
	if expected_pids.is_empty():
		var sp0 := String(active_project.get("site_pid", ""))
		if not sp0.is_empty():
			expected_pids = [sp0]
	var removed := _remove_project_site_markers(tile_map, active_project)
	for ep in expected_pids:
		if tile_map.placements.has(String(ep)):
			for r in removed:
				tile_map.add_placement(r)
			return {"ok": false, "reason": "site_marker_remove_failed"}
	active_project = {}
	return {"ok": true}


func complete_funded_project(tile_map: IsleTileMapScript) -> Dictionary:
	## Runs at 05:00 rollover (or immediate build test) once donated >= cost!
	## Restores all site markers if validation fails so funded projects NEVER silently lose their sign!
	if active_project.is_empty() or tile_map == null:
		return {"ok": false, "reason": "none"}
	if tile_map.write_fence:
		return {"ok": false, "reason": "map_write_fenced"}
	if int(active_project.get("donated", 0)) < int(active_project.get("cost", 1)):
		return {"ok": false, "reason": "not_funded"}
	var proj := active_project.duplicate(true)
	var removed_markers := _remove_project_site_markers(tile_map, proj)

	var kind := String(proj.get("kind", "bridge"))
	var cx := int(proj.get("cx", 0))
	var cz := int(proj.get("cz", 0))
	var dir := String(proj.get("dir", "east"))
	var style := String(proj.get("style", "log_bridge"))
	var touched: Dictionary = {}
	for rm in removed_markers:
		touched[IsleTileMapScript.cell_to_acre(int(rm.get("cx", cx)), int(rm.get("cz", cz)))] = true

	if kind == "bridge":
		var span := int(proj.get("span", 3))
		var chk := validate_bridge_site(tile_map, cx, cz, dir, span)
		if not bool(chk.get("ok", false)):
			for rm in removed_markers:
				tile_map.add_placement(rm)
			return chk
		var bid := String(proj["id"])
		if not tile_map.add_bridge(bid, cx, cz, String(chk["dir"]), int(chk["span"]), style):
			for rm in removed_markers:
				tile_map.add_placement(rm)
			return {"ok": false, "reason": "add_bridge_failed"}
		built_bridges.append({"id": bid, "style": style, "cx": cx, "cz": cz, "dir": String(chk["dir"]), "span": int(chk["span"])})
		for c_v in (chk["span_cells"] as Array) + (chk["anchors"] as Array):
			var c: Vector2i = c_v as Vector2i
			touched[IsleTileMapScript.cell_to_acre(c.x, c.y)] = true
	else:
		var chk := validate_incline_site(tile_map, cx, cz, dir)
		if not bool(chk.get("ok", false)):
			for rm in removed_markers:
				tile_map.add_placement(rm)
			return chk
		var cells_arr: Array = []
		var placed_ramps: Array[Vector2i] = []
		for c_v in (chk["cells"] as Array):
			var c: Vector2i = c_v as Vector2i
			tile_map.set_ramp(c.x, c.y, dir, style)
			if tile_map.get_ramp_at(c.x, c.y).is_empty():
				for pr in placed_ramps:
					tile_map.clear_ramp(pr.x, pr.y)
				for rm in removed_markers:
					tile_map.add_placement(rm)
				return {"ok": false, "reason": "set_ramp_failed"}
			placed_ramps.append(c)
			cells_arr.append([c.x, c.y])
			touched[IsleTileMapScript.cell_to_acre(c.x, c.y)] = true
		for lc_v in (chk.get("landing_cells", []) as Array):
			var lc: Vector2i = lc_v as Vector2i
			touched[IsleTileMapScript.cell_to_acre(lc.x, lc.y)] = true
		built_inclines.append({"id": String(proj["id"]), "style": style, "cx": cx, "cz": cz, "dir": dir, "cells": cells_arr})

	active_project = {}
	return {"ok": true, "completed_kind": kind, "completed_id": String(proj["id"]), "touched_acres": touched.keys()}


static func auto_find_bridge_site(tile_map: IsleTileMapScript) -> Dictionary:
	## Scans island freshwater (rivers & ponds) for a valid 2..5 tile bridge crossing (preferring near Plaza!)
	if tile_map == null:
		return {"ok": false}
	var po := tile_map.get_plaza_origin()
	var best: Dictionary = {}
	var best_d := 1e9
	for cz in range(14, IsleTileMapScript.HEIGHT - 14):
		for cx in range(12, IsleTileMapScript.WIDTH - 12):
			var g := tile_map.get_ground(cx, cz)
			if g != IsleTileMapScript.Ground.RIVER and g != IsleTileMapScript.Ground.POND:
				continue
			for dir in ["east", "south"]:
				var dx := 1 if dir == "east" else 0
				var dz := 1 if dir == "south" else 0
				if not tile_map.get_walkable_land(cx - dx, cz - dz):
					continue
				for sp in [2, 3, 4, 5]:
					if not tile_map.get_walkable_land(cx + dx * sp, cz + dz * sp):
						continue
					var chk := validate_bridge_site(tile_map, cx, cz, dir, sp)
					if bool(chk.get("ok", false)):
						var d := Vector2(float(cx - po.x), float(cz - po.y)).length()
						if d < best_d:
							best_d = d
							best = {"ok": true, "cx": cx, "cz": cz, "dir": dir, "span": sp}
	return best if not best.is_empty() else {"ok": false}


static func auto_find_incline_site(tile_map: IsleTileMapScript) -> Dictionary:
	## Scans cliff edges for a valid 2-wide incline transition connecting L1 -> L2 or L2 -> L3!
	if tile_map == null:
		return {"ok": false}
	var po := tile_map.get_plaza_origin()
	var best: Dictionary = {}
	var best_d := 1e9
	const DIRS: Array[String] = ["north", "south", "east", "west"]
	const STEPS: Array[Vector2i] = [Vector2i(0, -1), Vector2i(0, 1), Vector2i(1, 0), Vector2i(-1, 0)]
	for cz in range(12, IsleTileMapScript.HEIGHT - 12):
		for cx in range(12, IsleTileMapScript.WIDTH - 12):
			var h := tile_map.get_height(cx, cz)
			if h != 1 and h != 2:
				continue
			for di in range(4):
				var step := STEPS[di]
				if tile_map.get_height(cx + step.x, cz + step.y) != h + 1:
					continue
				var dir := DIRS[di]
				var chk := validate_incline_site(tile_map, cx, cz, dir)
				if bool(chk.get("ok", false)):
					var d := Vector2(float(cx - po.x), float(cz - po.y)).length()
					if d < best_d:
						best_d = d
						best = {"ok": true, "cx": cx, "cz": cz, "dir": dir}
	return best if not best.is_empty() else {"ok": false}


func _read_strict_int(d: Dictionary, key: String, default_val: int, err_tag: String) -> int:
	if not d.has(key):
		return default_val
	var v: Variant = d[key]
	if v is int:
		return int(v)
	if v is float:
		var fv := float(v)
		if is_nan(fv) or is_inf(fv) or absf(fv) > 9007199254740991.0 or fv != floor(fv):
			_import_errors.append(err_tag)
			return default_val
		return int(fv)
	_import_errors.append(err_tag)
	return default_val


func to_dict() -> Dictionary:
	return {
		"_v": 1,
		"proj_seq": _proj_seq,
		"active_project": active_project.duplicate(true),
		"built_bridges": built_bridges.duplicate(true),
		"built_inclines": built_inclines.duplicate(true),
	}


func from_dict(d: Dictionary) -> void:
	reset_fresh(0)
	var raw_seq := _read_strict_int(d, "proj_seq", 0, "invalid_proj_seq")
	if raw_seq < 0:
		_import_errors.append("negative_proj_seq")
	_proj_seq = maxi(0, raw_seq)
	if d.has("active_project"):
		var ap_v: Variant = d.get("active_project")
		if ap_v is Dictionary:
			active_project = (ap_v as Dictionary).duplicate(true)
			if not active_project.is_empty():
				var ak := String(active_project.get("kind", ""))
				if not (ak in ["bridge", "incline"]):
					_import_errors.append("invalid_active_project_kind")
				var ac := _read_strict_int(active_project, "cost", -1, "invalid_active_project_cost")
				var ad := _read_strict_int(active_project, "donated", -1, "invalid_active_project_donated")
				if ac <= 0 or ad < 0 or ad > ac:
					_import_errors.append("invalid_active_project_amounts")
				var sp_v: Variant = active_project.get("site_pids", [])
				if active_project.has("site_pids") and not (sp_v is Array):
					_import_errors.append("invalid_active_project_site_pids")
		else:
			_import_errors.append("invalid_active_project_type")
	if d.has("built_bridges"):
		var bb_v: Variant = d.get("built_bridges")
		if bb_v is Array:
			for bv in (bb_v as Array):
				if bv is Dictionary:
					built_bridges.append((bv as Dictionary).duplicate(true))
				else:
					_import_errors.append("invalid_built_bridge_entry")
		else:
			_import_errors.append("invalid_built_bridges_type")
	if d.has("built_inclines"):
		var bi_v: Variant = d.get("built_inclines")
		if bi_v is Array:
			for iv in (bi_v as Array):
				if iv is Dictionary:
					built_inclines.append((iv as Dictionary).duplicate(true))
				else:
					_import_errors.append("invalid_built_incline_entry")
		else:
			_import_errors.append("invalid_built_inclines_type")


func validate_state() -> Array[String]:
	var errs: Array[String] = []
	for ie in _import_errors:
		errs.append(ie)
	if built_bridges.size() > MAX_BRIDGES:
		errs.append("bridges_exceed_cap")
	if built_inclines.size() > MAX_INCLINES:
		errs.append("inclines_exceed_cap")
	if not active_project.is_empty():
		var ak := String(active_project.get("kind", ""))
		if not (ak in ["bridge", "incline"]):
			errs.append("invalid_active_project_kind")
		var ac := int(active_project.get("cost", 0))
		var ad := int(active_project.get("donated", -1))
		if ac <= 0 or ad < 0 or ad > ac:
			errs.append("invalid_active_project_amounts")
	return errs
