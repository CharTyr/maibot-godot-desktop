extends RefCounted
## Transient edit journal. Stack movement happens only after the session commits.
const Map = preload("res://scripts/isle/world/isle_tile_map.gd")
const TF = preload("res://scripts/isle/activities/isle_terraforming.gd")
const Ledger = preload("res://scripts/isle/activities/isle_build_materials.gd")
const VoxelBlocks = preload("res://scripts/isle/world/isle_voxel_blocks.gd")
const MAX_TERRAFORM_UNDO := 64
const ROAD := {Map.PathKind.STONE: "stone", Map.PathKind.BRICK: "clay", Map.PathKind.TERRACOTTA: "clay", Map.PathKind.WOOD: "wood_soft"}
const MODULES := ["tile_map", "terraforming", "designs", "homes", "residents"]

var undo: Array = []
var redo: Array = []
var drawing := false
var stroke_start_lv := -1
var last := Vector2i(-1, -1)
var corner := 1
var voxel_drawing := false
var voxel_stroke_vy := -1
var voxel_removing := false
var voxel_last := Vector2i(-1, -1)
var _voxel_seen := {}
var _pending := []
var _seen := {}


func begin(c: Vector2i, height: int) -> void:
	finish()
	drawing = true
	stroke_start_lv = height
	last = c


func begin_voxel(vpos: Vector3i, removing: bool) -> void:
	finish()
	voxel_drawing = true
	voxel_stroke_vy = vpos.y
	voxel_removing = removing
	voxel_last = Vector2i(vpos.x, vpos.z)


func voxel_line_to(vxz: Vector2i) -> Array[Vector3i]:
	var out: Array[Vector3i] = []
	if not voxel_drawing or voxel_stroke_vy < 0:
		return out
	var pts := VoxelBlocks.bresenham_voxel_xz(voxel_last, vxz)
	voxel_last = vxz
	for pt in pts:
		if not _voxel_seen.has(pt):
			_voxel_seen[pt] = true
			out.append(Vector3i(pt.x, voxel_stroke_vy, pt.y))
	return out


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
	_voxel_seen.clear()
	drawing = false
	voxel_drawing = false
	voxel_stroke_vy = -1
	voxel_removing = false


static func snapshot(tm: Map, designs: Variant, c: Vector2i) -> Dictionary:
	return {"ground": tm.get_ground(c.x, c.y), "height": tm.get_height(c.x, c.y), "path": tm.get_path(c.x, c.y),
		"chamfer": tm.get_chamfer(c.x, c.y), "design_id": designs.ground.get("%d,%d" % [c.x, c.y], "")}


static func cost(op: String, ground: int, path: int) -> Dictionary:
	if op.begins_with("voxel_place_"):
		var mat_id := int(op.trim_prefix("voxel_place_"))
		return VoxelBlocks.material_cost(mat_id)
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


static func _ledger_for(k: Variant) -> Ledger:
	var cid := String(k.get("controlled_cid")).strip_edges().to_lower()
	var eff_cid := cid if not cid.is_empty() else "clover"
	var rpk: Variant = k.call("get_resident_pockets", eff_cid) if k.has_method("get_resident_pockets") else k.pockets
	if rpk == null:
		rpk = k.pockets
	var shared_homes: Variant = k.call("get_shared_homes_for_materials", eff_cid) if k.has_method("get_shared_homes_for_materials") else k.home
	return Ledger.new(rpk, shared_homes)


func apply_voxel(k: Variant, vpos: Vector3i, mat_id: int, shape_id: int, rot_q: int, removing: bool) -> Dictionary:
	var tm: Map = k.tile_map
	var pc: Vector2i = k.get_player_cell()
	var actors: Array[Vector2i] = k._collect_active_npc_cells()
	var all_actors: Array[Vector2i] = actors.duplicate()
	if not all_actors.has(pc):
		all_actors.append(pc)
	var homes_ref: Variant = k.get("homes")
	var res: Dictionary = k.session.commit_op("player", "voxel_build", func() -> Dictionary:
		var prev_packed := VoxelBlocks.get_block_v(tm, vpos)
		var prev_meta := VoxelBlocks.get_block_meta(tm, vpos)
		var next_packed := 0
		var net: Dictionary = {}
		if removing:
			var chk_r := VoxelBlocks.can_remove_block(tm, vpos)
			if not bool(chk_r.get("ok", false)):
				return chk_r
			var prev_info := VoxelBlocks.unpack_block(prev_packed)
			var base_c := VoxelBlocks.material_cost(int(prev_info["mat_id"]))
			for item_id in base_c.keys():
				net[item_id] = -int(base_c[item_id])
			next_packed = 0
		else:
			var chk_p := VoxelBlocks.can_place_block(tm, vpos, all_actors, homes_ref, shape_id)
			if not bool(chk_p.get("ok", false)):
				return chk_p
			next_packed = VoxelBlocks.pack_block(mat_id, shape_id, rot_q)
			if prev_packed == next_packed:
				return {"ok": false, "reason": "unchanged"}
			net = VoxelBlocks.material_cost(mat_id)
		var payment := _ledger_for(k).consume_build_materials(net)
		if not payment.ok:
			return payment
		var wr := VoxelBlocks.set_block(tm, vpos.x, vpos.y, vpos.z, next_packed)
		if not bool(wr.get("ok", false)):
			return wr
		var op_name := "voxel_remove" if removing else "voxel_place"
		wr["op"] = op_name
		wr["cells"] = [wr["cell"] as Vector2i]
		wr["voxel_acres"] = wr["dirty_acres"]
		wr["sea_changed"] = bool(wr.get("bridge_changed", false))
		wr["record"] = {
			"kind": "voxel",
			"vx": vpos.x,
			"vy": vpos.y,
			"vz": vpos.z,
			"before_packed": prev_packed,
			"after_packed": next_packed,
			"before_meta": prev_meta.duplicate(true),
			"after_meta": {},
			"net_materials_spent": net,
			"receipt": payment.receipt,
			"op": op_name,
		}
		return wr
	, "", {}, true, PackedStringArray(MODULES))
	if res.ok:
		_pending.append(res.record)
		redo.clear()
		if not voxel_drawing:
			finish()
	return res


func apply_voxel_stamp(k: Variant, origin_vpos: Vector3i, stamp: Dictionary, rot_steps: int) -> Dictionary:
	## Atomic multi-block blueprint stamp placement: checks all target slots, debits total base
	## materials in one transaction, writes all blocks, and pushes ONE single undoable record!
	finish()
	var tm: Map = k.tile_map
	var pc: Vector2i = k.get_player_cell()
	var actors: Array[Vector2i] = k._collect_active_npc_cells()
	var all_actors: Array[Vector2i] = actors.duplicate()
	if not all_actors.has(pc):
		all_actors.append(pc)
	var homes_ref: Variant = k.get("homes")
	var res: Dictionary = k.session.commit_op("player", "voxel_build", func() -> Dictionary:
		var plan := VoxelBlocks.plan_stamp_placement(tm, stamp, origin_vpos, rot_steps, all_actors, homes_ref)
		if not bool(plan.get("ok", false)):
			return {"ok": false, "reason": String(plan.get("reason", "stamp_blocked"))}
		var to_place: Array = plan["blocks_to_place"] as Array
		var total_cost: Dictionary = plan["cost"] as Dictionary
		var payment := _ledger_for(k).consume_build_materials(total_cost)
		if not payment.ok:
			return payment
		var entries: Array[Dictionary] = []
		var dirty_acres: Array[Vector2i] = []
		var touched_cells: Array[Vector2i] = []
		var bridge_any := false
		var surface_any := false
		for item_v in to_place:
			var item := item_v as Dictionary
			var vp := item["vpos"] as Vector3i
			var pk := int(item["packed"])
			var prev_pk := VoxelBlocks.get_block_v(tm, vp)
			var prev_md := VoxelBlocks.get_block_meta(tm, vp)
			var wr := VoxelBlocks.set_block(tm, vp.x, vp.y, vp.z, pk)
			if not bool(wr.get("ok", false)):
				continue
			if bool(wr.get("bridge_changed", false)):
				bridge_any = true
			if bool(wr.get("surface_changed", false)):
				surface_any = true
			var bc := wr["cell"] as Vector2i
			if not touched_cells.has(bc):
				touched_cells.append(bc)
			for dac in (wr["dirty_acres"] as Array):
				var dac_v := dac as Vector2i
				if not dirty_acres.has(dac_v):
					dirty_acres.append(dac_v)
			entries.append({"vx": vp.x, "vy": vp.y, "vz": vp.z, "before_packed": prev_pk, "after_packed": pk, "before_meta": prev_md.duplicate(true)})
		if entries.is_empty():
			return {"ok": false, "reason": "unchanged"}
		return {
			"ok": true,
			"op": "voxel_stamp",
			"count": entries.size(),
			"cells": touched_cells,
			"voxel_acres": dirty_acres,
			"bridge_changed": bridge_any,
			"surface_changed": surface_any,
			"sea_changed": bridge_any,
			"record": {
				"kind": "voxel_stamp",
				"blocks": entries,
				"net_materials_spent": total_cost,
				"receipt": payment.receipt,
				"op": "voxel_stamp",
			},
		}
	, "", {}, true, PackedStringArray(MODULES))
	if bool(res.get("ok", false)):
		_pending.append(res.record)
		redo.clear()
		finish()
	return res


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
		var payment := _ledger_for(k).consume_build_materials(net)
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
	var ledger := _ledger_for(k)
	var actors: Array[Vector2i] = k._collect_active_npc_cells()
	var result: Dictionary = k.session.commit_op("player", "terraform_history", func() -> Dictionary:
		var cells := []
		var acres := []
		var voxel_acres: Array[Vector2i] = []
		var water := []
		var sea := false
		var vox_surface_changed := false
		var skipped := {}
		var pc_rep: Vector2i = k.get_player_cell()
		var all_actors: Array[Vector2i] = actors.duplicate()
		if not all_actors.has(pc_rep):
			all_actors.append(pc_rep)
		var homes_ref: Variant = k.get("homes")
		for rec: Dictionary in batch:
			if String(rec.get("kind", "")) == "voxel_stamp":
				var blk_list: Array = rec.get("blocks", []) as Array
				if blk_list.is_empty():
					continue
				# Validate entire stamp batch before mutating any block or ledger!
				var stamp_ok := true
				for be_v in blk_list:
					var be := be_v as Dictionary
					var vp_s := Vector3i(int(be["vx"]), int(be["vy"]), int(be["vz"]))
					var dest_s := int(be["after_packed"] if forward else be["before_packed"])
					var prev_s := int(be["before_packed"] if forward else be["after_packed"])
					if VoxelBlocks.get_block_v(tm, vp_s) != prev_s:
						skipped = {"ok": false, "reason": "cell_changed"}
						stamp_ok = false
						break
					if dest_s > 0:
						var sh_s := (dest_s >> 5) & 0x0F
						var sg := VoxelBlocks.can_place_block(tm, vp_s, all_actors, homes_ref, sh_s)
						if not bool(sg.get("ok", false)):
							skipped = sg
							stamp_ok = false
							break
					else:
						var sr := VoxelBlocks.can_remove_block(tm, vp_s)
						if not bool(sr.get("ok", false)):
							skipped = sr
							stamp_ok = false
							break
				if not stamp_ok:
					continue
				var snet := {}
				for id in rec.net_materials_spent:
					snet[id] = int(rec.net_materials_spent[id]) * (1 if forward else -1)
				var spay := ledger.consume_build_materials(snet, rec.receipt)
				if not spay.ok:
					skipped = spay
					continue
				rec.receipt = spay.receipt
				for be_v in blk_list:
					var be := be_v as Dictionary
					var vp_s := Vector3i(int(be["vx"]), int(be["vy"]), int(be["vz"]))
					var dest_s := int(be["after_packed"] if forward else be["before_packed"])
					var wr_s := VoxelBlocks.set_block(tm, vp_s.x, vp_s.y, vp_s.z, dest_s)
					if dest_s > 0 and not forward:
						var smd_v: Variant = be.get("before_meta", {})
						if smd_v is Dictionary and not (smd_v as Dictionary).is_empty():
							VoxelBlocks.set_block_meta(tm, vp_s, (smd_v as Dictionary).duplicate(true))
					if bool(wr_s.get("bridge_changed", false)):
						sea = true
					if bool(wr_s.get("surface_changed", false)):
						vox_surface_changed = true
					cells.append(VoxelBlocks.voxel_to_big_cell(vp_s.x, vp_s.z))
					for vac_s in VoxelBlocks.dirty_acres_for_voxel(vp_s.x, vp_s.z):
						if not voxel_acres.has(vac_s):
							voxel_acres.append(vac_s)
				moved.append(rec)
				continue
			if String(rec.get("kind", "")) == "voxel":
				var vpos := Vector3i(int(rec["vx"]), int(rec["vy"]), int(rec["vz"]))
				var dest_p := int(rec["after_packed"] if forward else rec["before_packed"])
				var prev_p := int(rec["before_packed"] if forward else rec["after_packed"])
				if VoxelBlocks.get_block_v(tm, vpos) != prev_p:
					skipped = {"ok": false, "reason": "cell_changed"}
					continue
				if dest_p > 0:
					var vg := VoxelBlocks.can_place_block(tm, vpos, all_actors, homes_ref, (dest_p >> 5) & 0x0F)
					if not bool(vg.get("ok", false)):
						skipped = vg
						continue
				else:
					var vr := VoxelBlocks.can_remove_block(tm, vpos)
					if not bool(vr.get("ok", false)):
						skipped = vr
						continue
				var vnet := {}
				for id in rec.net_materials_spent:
					vnet[id] = int(rec.net_materials_spent[id]) * (1 if forward else -1)
				var vpay := ledger.consume_build_materials(vnet, rec.receipt)
				if not vpay.ok:
					skipped = vpay
					continue
				rec.receipt = vpay.receipt
				var wr := VoxelBlocks.set_block(tm, vpos.x, vpos.y, vpos.z, dest_p)
				if not bool(wr.get("ok", false)):
					skipped = wr
					continue
				if dest_p > 0:
					var tmd_v: Variant = rec.get("after_meta", {}) if forward else rec.get("before_meta", {})
					if tmd_v is Dictionary and not (tmd_v as Dictionary).is_empty():
						VoxelBlocks.set_block_meta(tm, vpos, (tmd_v as Dictionary).duplicate(true))
				if bool(wr.get("bridge_changed", false)):
					sea = true
				if bool(wr.get("surface_changed", false)):
					vox_surface_changed = true
				var bc := VoxelBlocks.voxel_to_big_cell(vpos.x, vpos.z)
				cells.append(bc)
				for vac in VoxelBlocks.dirty_acres_for_voxel(vpos.x, vpos.z):
					if not voxel_acres.has(vac):
						voxel_acres.append(vac)
				moved.append(rec)
				continue
			var c := Vector2i(rec.cx, rec.cz)
			var dest: Dictionary = rec.after if forward else rec.before
			var prev: Dictionary = rec.before if forward else rec.after
			var guard := TF.can_terraform_cell(rec.op, c.x, c.y, tm, pc_rep, actors)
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
		return {"ok": true, "dirty_acres": acres, "voxel_acres": voxel_acres, "cells": cells, "sea_changed": sea, "surface_changed": vox_surface_changed, "skipped": skipped}
	, "", {}, true, PackedStringArray(MODULES))
	if result.ok:
		source.pop_back()
		var target := undo if forward else redo
		target.append(moved)
	return result
