extends RefCounted
class_name IsleConstruction
## v8 compatibility shell. The map owns all finished infrastructure.
const Infra = preload("res://scripts/isle/facilities/isle_infrastructure.gd")
const IsleTileMapScript = preload("res://scripts/isle/world/isle_tile_map.gd")
const IsleWalletScript = preload("res://scripts/isle/player/isle_wallet.gd")

const MAX_BRIDGES := Infra.MAX_BRIDGES
const MAX_INCLINES := Infra.MAX_INCLINES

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


func migrate_legacy(k) -> Dictionary:
	var m: IsleTileMapScript = k.tile_map
	if m.write_fence:
		return {"ok": false, "reason": "map_write_fenced"}
	var refund := int(active_project.get("donated", 0))
	var wallet: IsleWalletScript = k.wallet
	for pid in m.placements.keys():
		if m.placements[pid].get("kind") == "construction_site":
			m.remove_placement(pid)
	var result := Infra.backfill(m, k.db)
	if not result.ok:
		return result
	if refund > 0:
		var bank := mini(refund, IsleWalletScript.ABD_CAP - wallet.abd_bells)
		var cash := mini(refund - bank, IsleWalletScript.POCKET_BELLS_CAP - wallet.pocket_bells)
		var pending := refund - bank - cash
		wallet.abd_bells += bank
		wallet.pocket_bells += cash
		var note := "旧桥坡工程已退还 %d G（存款 %d，口袋 %d）" % [refund, bank, cash]
		if pending > 0:
			note += "，余额 %d G 请到信箱领取" % pending
			k.mailbox.deliver_letter("家园管理", "桥坡工程退款", note, k.clock.get_current_day_key(), {"bells": pending})
		k.villagers.life.record(k, "construction", note, {"refund": refund}, ["clover"])
	active_project.clear()
	built_bridges.clear()
	built_inclines.clear()
	return {"ok": true, "refund": refund}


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
