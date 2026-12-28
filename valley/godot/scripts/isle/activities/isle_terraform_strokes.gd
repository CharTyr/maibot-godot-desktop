extends RefCounted
## Transient edit journal. Stack movement happens only after the session commits.
const Map = preload("res://scripts/isle/world/isle_tile_map.gd")
const TF = preload("res://scripts/isle/activities/isle_terraforming.gd")
const Ledger = preload("res://scripts/isle/activities/isle_build_materials.gd")
const MAX_TERRAFORM_UNDO := 64
const ROAD := {Map.PathKind.STONE: "stone", Map.PathKind.BRICK: "clay", Map.PathKind.TERRACOTTA: "clay", Map.PathKind.WOOD: "wood_soft"}
const MODULES := ["tile_map", "terraforming", "designs", "homes", "residents"]

var undo: Array = []
var redo: Array = []
var drawing := false
var stroke_start_lv := -1
var last := Vector2i(-1, -1)
var corner := 1
var _pending := []
var _seen := {}


func begin(c: Vector2i, height: int) -> void:
	finish()
	drawing = true
	stroke_start_lv = height
	last = c


func line_to(c: Vector2i) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var step := (c - last).sign()
	var delta := (c - last).abs()
	var err := delta.x - delta.y
	while true:
		if not _seen.has(last):
			out.append(last)
			_seen[last] = true
		if last == c:
			break
		var twice := err * 2
		if twice > -delta.y:
			err -= delta.y
			last.x += step.x
		if twice < delta.x:
			err += delta.x
			last.y += step.y
	return out


func finish() -> void:
	if not _pending.is_empty():
		undo.append(_pending)
		if undo.size() > MAX_TERRAFORM_UNDO:
			undo.pop_front()
	_pending = []
	_seen.clear()
	drawing = false


static func snapshot(tm: Map, designs: Variant, c: Vector2i) -> Dictionary:
	return {"ground": tm.get_ground(c.x, c.y), "height": tm.get_height(c.x, c.y), "path": tm.get_path(c.x, c.y),
		"chamfer": tm.get_chamfer(c.x, c.y), "design_id": designs.ground.get("%d,%d" % [c.x, c.y], "")}


static func cost(op: String, ground: int, path: int) -> Dictionary:
	match op:
		"path":
			if ROAD.has(path):
				return {ROAD[path]: 1}
		"cliff_up":
			return {"stone": 1, "clay": 1}
		"reclaim_grass":
			return {"stone": 1, "clay": 1} if ground == Map.Ground.SEA else {"clay": 1}
		"reclaim_shore":
			return {"stone": 1} if ground == Map.Ground.SEA else {}
	return {}


func apply(k: Variant, c: Vector2i, raise_cliff: bool, bit: int) -> Dictionary:
	var tf: TF = k.terraforming
	var tm: Map = k.tile_map
	var before := snapshot(tm, k.designs, c)
	if drawing and tf.active_mode == "cliff" and before.height != stroke_start_lv:
		return {"ok": false, "reason": "stroke_layer"}
	var pc: Vector2i = k.get_player_cell()
	var actors: Array[Vector2i] = k._collect_active_npc_cells()
	var res: Dictionary = k.session.commit_op("player", "terraform", func() -> Dictionary:
		var edit: Dictionary
		match tf.active_mode:
			"path":
				edit = tf.apply_path_at(c.x, c.y, tf.selected_path_kind, tm, pc, actors, k.designs, tf.selected_design_slot)
			"water":
				edit = tf.apply_water_at(c.x, c.y, tm, pc, actors, k.designs, tf.water_op, tf.shore_kind)
			"cliff":
				edit = tf.apply_cliff_at(c.x, c.y, raise_cliff, tm, pc, actors, k.designs)
			"chamfer":
				edit = tf.apply_chamfer_toggle_at(c.x, c.y, bit, tm, pc, actors)
			_:
				return {"ok": false, "reason": "invalid_mode"}
		if not edit.ok:
			return edit
		var after := snapshot(tm, k.designs, c)
		if before == after:
			return {"ok": false, "reason": "unchanged"}
		var net := cost(edit.op, before.ground, after.path)
		if ROAD.has(before.path) and (before.path != after.path or edit.op == "path"):
			var old: String = ROAD[before.path]
			net[old] = int(net.get(old, 0)) - 1
		var payment := Ledger.new(k.pockets, k.home).consume_build_materials(net)
		if not payment.ok:
			return payment
		edit.record = {"cx": c.x, "cz": c.y, "before": before, "after": after, "net_materials_spent": net, "receipt": payment.receipt, "op": edit.op}
		edit.cells = [c]
		edit.sea_changed = _coast_changed(before, after)
		return edit
	, "", {}, true, PackedStringArray(MODULES))
	if res.ok:
		_pending.append(res.record)
		redo.clear()
		if not drawing:
			finish()
	return res


static func _coast_changed(a: Dictionary, b: Dictionary) -> bool:
	return a.ground != b.ground and (a.ground in [Map.Ground.SEA, Map.Ground.BEACH] or b.ground in [Map.Ground.SEA, Map.Ground.BEACH])


func replay(k: Variant, forward: bool) -> Dictionary:
	finish()
	var source := redo if forward else undo
	if source.is_empty():
		return {"ok": false, "reason": "no_history"}
	var batch: Array = source.back().duplicate(true)
	batch.reverse()
	var moved := []
	var tm: Map = k.tile_map
	var ledger := Ledger.new(k.pockets, k.home)
	var actors: Array[Vector2i] = k._collect_active_npc_cells()
	var result: Dictionary = k.session.commit_op("player", "terraform_history", func() -> Dictionary:
		var cells := []
		var acres := []
		var water := []
		var sea := false
		var skipped := {}
		for rec: Dictionary in batch:
			var c := Vector2i(rec.cx, rec.cz)
			var dest: Dictionary = rec.after if forward else rec.before
			var prev: Dictionary = rec.before if forward else rec.after
			var guard := TF.can_terraform_cell(rec.op, c.x, c.y, tm, k.get_player_cell(), actors)
			if not guard.ok:
				skipped = guard
				continue
			var now := snapshot(tm, k.designs, c)
			if now.ground in [Map.Ground.POND, Map.Ground.RIVER] and prev.ground in [Map.Ground.POND, Map.Ground.RIVER]:
				now.ground = prev.ground
			if now != prev or (dest.design_id != "" and k.designs.get_slot_by_id(dest.design_id).is_empty()):
				skipped = {"ok": false, "reason": "cell_changed"}
				continue
			var net := {}
			for id in rec.net_materials_spent:
				net[id] = int(rec.net_materials_spent[id]) * (1 if forward else -1)
			var payment := ledger.consume_build_materials(net, rec.receipt)
			if not payment.ok:
				skipped = payment
				continue
			rec.receipt = payment.receipt
			tm.set_height(c.x, c.y, dest.height)
			tm.set_ground(c.x, c.y, dest.ground)
			tm.set_path(c.x, c.y, dest.path)
			tm.set_chamfer(c.x, c.y, dest.chamfer)
			k.designs.erase_from_ground(c.x, c.y)
			if dest.design_id != "":
				var design: Dictionary = k.designs.apply_to_ground(tm, c.x, c.y, dest.design_id)
				if not design.ok:
					return design
			sea = sea or _coast_changed(prev, dest)
			if prev.ground != dest.ground:
				water.append(c)
			for ac in TF.compute_dirty_acres_with_halo(c.x, c.y):
				if not acres.has(ac):
					acres.append(ac)
			cells.append(c)
			moved.append(rec)
		if cells.is_empty():
			return skipped
		if not water.is_empty():
			TF.refresh_water(tm, water, acres)
		return {"ok": true, "dirty_acres": acres, "cells": cells, "sea_changed": sea, "skipped": skipped}
	, "", {}, true, PackedStringArray(MODULES))
	if result.ok:
		source.pop_back()
		var target := undo if forward else redo
		target.append(moved)
	return result
