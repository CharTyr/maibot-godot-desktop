extends RefCounted
class_name IsleTerraforming
## MaiValley ACNH M7 3D Island Designer Terraforming Engine.
## Enforces:
##   - 3-tier inland height ceiling (`height in {1, 2, 3}`, strict Tier-4 ban!)
##   - 10-category safety guard (`can_terraform_cell`) protecting Mystery Island fence, coast, plaza,
##     airport/pier/secret beach, 3x3 river mouths, bridges+abutments, ramps+approaches, buildings+2-tile porches,
##     placements, and player/NPC cells
##   - 10 unlockable permits (7 standard paths + custom path + waterscaping + cliff construction)
##   - Explicit 45-degree cliff/water chamfer toggle + 4-direction cliff waterfalls + water-retaining-wall guard
##   - Bounded BFS freshwater classification (RIVER vs POND) & 1-tile halo `dirty_acres` computation.

const IsleTileMapScript = preload("res://scripts/isle/world/isle_tile_map.gd")
const IsleBuildingSitesScript = preload("res://scripts/isle/facilities/isle_building_sites.gd")

const VALID_MODES: Array[String] = ["path", "water", "cliff", "chamfer"]
const VALID_PERMIT_IDS: Array[String] = [
	"permit_path_dirt",
	"permit_path_dark_dirt",
	"permit_path_sand",
	"permit_path_arched_tile",
	"permit_path_brick",
	"permit_path_wood",
	"permit_path_terracotta",
	"permit_path_custom",
	"permit_waterscaping",
	"permit_cliff",
]
const PATH_KIND_TO_PERMIT: Dictionary = {
	1: "permit_path_dirt",
	2: "permit_path_dark_dirt",
	3: "permit_path_sand",
	4: "permit_path_arched_tile",
	5: "permit_path_brick",
	6: "permit_path_wood",
	7: "permit_path_terracotta",
	8: "permit_path_custom",
}

const MAX_CLIFF_TIER: int = 3
const BORDER_MARGIN: int = 6
const BFS_WATER_LIMIT: int = 512

var helmet_on: bool = false
var unlocked_permits: Array[String] = []
var active_mode: String = "path" # "path" | "water" | "cliff" | "chamfer"
var selected_path_kind: int = IsleTileMapScript.PathKind.STONE
var selected_design_slot: int = 0
var edits_count: int = 0
var _import_errors: Array[String] = []


func reset_fresh() -> void:
	helmet_on = false
	unlocked_permits.clear()
	active_mode = "path"
	selected_path_kind = IsleTileMapScript.PathKind.STONE
	selected_design_slot = 0
	edits_count = 0
	_import_errors.clear()


func has_permit(permit_id: String) -> bool:
	return unlocked_permits.has(permit_id)


func unlock_permit(permit_id: String) -> Dictionary:
	if not VALID_PERMIT_IDS.has(permit_id):
		return {"ok": false, "reason": "unknown_permit"}
	if unlocked_permits.has(permit_id):
		return {"ok": true, "already_unlocked": true, "permit_id": permit_id}
	unlocked_permits.append(permit_id)
	return {"ok": true, "already_unlocked": false, "permit_id": permit_id}


func set_active_mode(mode: String) -> Dictionary:
	if not VALID_MODES.has(mode):
		return {"ok": false, "reason": "invalid_mode"}
	active_mode = mode
	return {"ok": true, "mode": active_mode}


func set_selected_path(path_kind: int, design_slot: int = -1) -> Dictionary:
	if path_kind < 0 or path_kind > 8:
		return {"ok": false, "reason": "invalid_path_kind"}
	selected_path_kind = path_kind
	if design_slot >= 0 and design_slot < 50:
		selected_design_slot = design_slot
	return {"ok": true, "path_kind": selected_path_kind, "design_slot": selected_design_slot}


func toggle_helmet(
	island_eval: Variant,
	onboarding: Variant,
	on_tour: bool,
	is_indoor: bool,
	is_swimming: bool,
	force_state: int = -1 # -1 toggle, 0 off, 1 on
) -> Dictionary:
	var want_on := (not helmet_on) if force_state < 0 else (force_state > 0)
	if not want_on:
		helmet_on = false
		return {"ok": true, "helmet_on": false}
	if on_tour or is_indoor or is_swimming:
		return {"ok": false, "reason": "must_be_main_island_land"}
	if island_eval == null or not bool(island_eval.get("island_designer_unlocked")):
		return {"ok": false, "reason": "designer_locked"}
	if onboarding != null and onboarding.has_method("is_app_unlocked") and not bool(onboarding.call("is_app_unlocked", "designer")):
		return {"ok": false, "reason": "designer_app_locked"}
	helmet_on = true
	return {"ok": true, "helmet_on": true}


func force_helmet_off() -> void:
	helmet_on = false


static func compute_dirty_acres_with_halo(cx: int, cz: int) -> Array[Vector2i]:
	var seen: Dictionary = {}
	var out: Array[Vector2i] = []
	for dz in range(-1, 2):
		for dx in range(-1, 2):
			var nx := clampi(cx + dx, 0, IsleTileMapScript.WIDTH - 1)
			var nz := clampi(cz + dz, 0, IsleTileMapScript.HEIGHT - 1)
			var ac := IsleTileMapScript.cell_to_acre(nx, nz)
			if not seen.has(ac):
				seen[ac] = true
				out.append(ac)
	return out


static func _is_bridge_or_abutment(tile_map: IsleTileMapScript, cx: int, cz: int) -> bool:
	if tile_map.is_bridge_cell(cx, cz):
		return true
	for b_v in tile_map.bridges.values():
		if not (b_v is Dictionary):
			continue
		var bd := b_v as Dictionary
		var bx := int(bd.get("cx", 0))
		var bz := int(bd.get("cz", 0))
		var span := clampi(int(bd.get("span", 3)), 2, 5)
		var dir := String(bd.get("dir", "east"))
		if dir == "east" or dir == "west":
			# Bridge occupies [bx..bx+span-1] x [bz..bz+1]; abutments at bx-1 and bx+span
			if cz >= bz and cz <= bz + 1 and (cx == bx - 1 or cx == bx + span):
				return true
		else:
			if cx >= bx and cx <= bx + 1 and (cz == bz - 1 or cz == bz + span):
				return true
	return false


static func _is_ramp_or_approach(tile_map: IsleTileMapScript, cx: int, cz: int) -> bool:
	if not tile_map.get_ramp_at(cx, cz).is_empty():
		return true
	for rk in tile_map.ramps.keys():
		var parts := String(rk).split(",")
		if parts.size() != 2:
			continue
		var rx := int(parts[0])
		var rz := int(parts[1])
		var rd: Dictionary = tile_map.ramps[rk] as Dictionary
		var d := String(rd.get("dir", "north"))
		var dv := Vector2i(0, -1)
		match d:
			"south": dv = Vector2i(0, 1)
			"east": dv = Vector2i(1, 0)
			"west": dv = Vector2i(-1, 0)
			_: dv = Vector2i(0, -1)
		if (cx == rx + dv.x and cz == rz + dv.y) or (cx == rx - dv.x and cz == rz - dv.y):
			return true
	return false


static func can_terraform_cell(
	op: String, # "path" | "water" | "cliff_up" | "cliff_down" | "chamfer"
	cx: int,
	cz: int,
	tile_map: IsleTileMapScript,
	actor_cell: Vector2i = Vector2i(-999, -999),
	npc_cells: Array[Vector2i] = []
) -> Dictionary:
	## Pure, side-effect-free 10-category safety guard for ALL terraforming operations!
	if tile_map == null:
		return {"ok": false, "reason": "missing_map"}
	# Guard 1: Mystery Island write_fence & map border
	if tile_map.write_fence:
		return {"ok": false, "reason": "write_fenced"}
	if tile_map.is_boundary_ridge(cx, cz) or cx < BORDER_MARGIN or cx >= IsleTileMapScript.WIDTH - BORDER_MARGIN or cz < BORDER_MARGIN or cz >= IsleTileMapScript.HEIGHT - BORDER_MARGIN:
		return {"ok": false, "reason": "map_border_locked"}

	var g := tile_map.get_ground(cx, cz)
	# Guard 2: Coastal boundary (SEA / BEACH / ROCK_SHORE) & 8-neighbor coast seal for water/cliff/chamfer
	if g in [IsleTileMapScript.Ground.SEA, IsleTileMapScript.Ground.BEACH, IsleTileMapScript.Ground.ROCK_SHORE]:
		return {"ok": false, "reason": "coastal_boundary_locked"}
	if op != "path":
		for dz in range(-1, 2):
			for dx in range(-1, 2):
				if dx == 0 and dz == 0:
					continue
				var ng := tile_map.get_ground(cx + dx, cz + dz)
				if ng in [IsleTileMapScript.Ground.SEA, IsleTileMapScript.Ground.BEACH, IsleTileMapScript.Ground.ROCK_SHORE]:
					return {"ok": false, "reason": "coastal_boundary_locked"}

	# Guard 3: Plaza & 1-tile apron (paths may be laid flush against the plaza border, never over plaza tiles)
	var po := tile_map.get_plaza_origin()
	var plaza_rect := Rect2i(po.x - 1, po.y - 1, 10, 8)
	if g == IsleTileMapScript.Ground.PLAZA or (op != "path" and plaza_rect.has_point(Vector2i(cx, cz))):
		return {"ok": false, "reason": "plaza_protected"}

	# Guard 4: Airport dock, pier & secret beach (paths may reach adjacent grass cells, never overwrite dock itself)
	if g == IsleTileMapScript.Ground.AIRPORT_DOCK:
		return {"ok": false, "reason": "landmark_protected"}
	if op != "path":
		for lmk in ["airport_tile", "pier_tile", "secret_beach_tile"]:
			var lv: Variant = tile_map.landmarks.get(lmk, null)
			if lv is Array and (lv as Array).size() >= 2:
				var lx := int((lv as Array)[0])
				var lz := int((lv as Array)[1])
				if abs(cx - lx) + abs(cz - lz) <= 2:
					return {"ok": false, "reason": "landmark_protected"}

	# Guard 5: 3x3 river mouths protection (water/cliff/chamfer locked; grass banks allow path paving)
	if op != "path":
		var rms: Variant = tile_map.landmarks.get("river_mouths", [])
		if rms is Array:
			for rm_v in (rms as Array):
				if rm_v is Array and (rm_v as Array).size() >= 2:
					var rx := int((rm_v as Array)[0])
					var rz := int((rm_v as Array)[1])
					if abs(cx - rx) <= 1 and abs(cz - rz) <= 1:
						return {"ok": false, "reason": "river_mouth_protected"}

	# Guard 6: Bridges & 1-tile abutments (paths may connect onto grass abutments right up to the bridge deck)
	if tile_map.is_bridge_cell(cx, cz) or (op != "path" and _is_bridge_or_abutment(tile_map, cx, cz)):
		return {"ok": false, "reason": "bridge_abutment_locked"}

	# Guard 7: Ramps/inclines & top/bottom approach tiles (paths may connect onto grass approach tiles)
	if not tile_map.get_ramp_at(cx, cz).is_empty() or (op != "path" and _is_ramp_or_approach(tile_map, cx, cz)):
		return {"ok": false, "reason": "incline_access_locked"}

	# Guard 8: All building footprints + 2-tile south porch aprons (paths may lead right up to building doorways)
	for pv in tile_map.placements.values():
		if not (pv is Dictionary):
			continue
		var p := pv as Dictionary
		if IsleBuildingSitesScript.BUILDING_KINDS.has(String(p.get("kind", ""))):
			var bx := int(p.get("cx", 0))
			var bz := int(p.get("cz", 0))
			var bw := maxi(1, int(p.get("w", 1)))
			var bh := maxi(1, int(p.get("h", 1)))
			var b_rect := Rect2i(bx, bz, bw, bh if op == "path" else (bh + 2))
			if b_rect.has_point(Vector2i(cx, cz)):
				return {"ok": false, "reason": "building_footprint_locked"}

	# Guard 9: Non-empty placement on cell
	var ex := tile_map.get_any_placement_at(cx, cz)
	if not ex.is_empty():
		return {"ok": false, "reason": "occupied_by_placement"}

	# Guard 10: Player or NPC standing on cell (paths allowed under feet; water/cliff/chamfer strictly forbidden!)
	if op != "path":
		var target_c := Vector2i(cx, cz)
		if target_c == actor_cell or npc_cells.has(target_c):
			return {"ok": false, "reason": "actor_standing_on_cell"}

	return {"ok": true}


func apply_path_at(
	cx: int,
	cz: int,
	path_kind: int,
	tile_map: IsleTileMapScript,
	actor_cell: Vector2i = Vector2i(-999, -999),
	npc_cells: Array[Vector2i] = [],
	designs: Variant = null,
	design_slot: int = 0
) -> Dictionary:
	if not helmet_on:
		return {"ok": false, "reason": "helmet_off"}
	if path_kind < 0 or path_kind > 8:
		return {"ok": false, "reason": "invalid_path_kind"}
	if path_kind > 0:
		var req_p := String(PATH_KIND_TO_PERMIT.get(path_kind, ""))
		if req_p.is_empty() or not has_permit(req_p):
			return {"ok": false, "reason": "permit_required", "permit_id": req_p}
	var gchk := can_terraform_cell("path", cx, cz, tile_map, actor_cell, npc_cells)
	if not bool(gchk.get("ok", false)):
		return gchk
	if tile_map.get_ground(cx, cz) != IsleTileMapScript.Ground.GRASS:
		return {"ok": false, "reason": "must_be_grass"}
	if path_kind == IsleTileMapScript.PathKind.CUSTOM:
		if designs == null or not designs.has_method("apply_to_ground"):
			return {"ok": false, "reason": "missing_designs"}
		var slots_arr: Array = designs.get("slots") as Array
		if design_slot < 0 or design_slot >= slots_arr.size():
			return {"ok": false, "reason": "invalid_design_slot"}
		var did := String((slots_arr[design_slot] as Dictionary).get("id", ""))
		var prev_pk := tile_map.get_path(cx, cz)
		tile_map.set_path(cx, cz, IsleTileMapScript.PathKind.NONE)
		var pr: Dictionary = designs.call("apply_to_ground", tile_map, cx, cz, did) as Dictionary
		if not bool(pr.get("ok", false)):
			tile_map.set_path(cx, cz, prev_pk)
			return pr
	else:
		if designs != null and designs.has_method("erase_from_ground"):
			designs.call("erase_from_ground", cx, cz)
	tile_map.set_path(cx, cz, path_kind)
	edits_count += 1
	return {"ok": true, "op": "path", "path_kind": path_kind, "cell": Vector2i(cx, cz), "dirty_acres": compute_dirty_acres_with_halo(cx, cz)}


func apply_water_at(
	cx: int,
	cz: int,
	tile_map: IsleTileMapScript,
	actor_cell: Vector2i = Vector2i(-999, -999),
	npc_cells: Array[Vector2i] = [],
	designs: Variant = null
) -> Dictionary:
	if not helmet_on:
		return {"ok": false, "reason": "helmet_off"}
	if not has_permit("permit_waterscaping"):
		return {"ok": false, "reason": "permit_required", "permit_id": "permit_waterscaping"}
	var gchk := can_terraform_cell("water", cx, cz, tile_map, actor_cell, npc_cells)
	if not bool(gchk.get("ok", false)):
		return gchk

	var g := tile_map.get_ground(cx, cz)
	var lv := tile_map.get_height(cx, cz)
	var dirty_set: Dictionary = {}
	for ac in compute_dirty_acres_with_halo(cx, cz):
		dirty_set[ac] = true

	if tile_map.is_freshwater_cell(cx, cz):
		# Fill water -> restore grass at same tier & clear any lingering custom overlay
		if designs != null and designs.has_method("erase_from_ground"):
			designs.call("erase_from_ground", cx, cz)
		tile_map.set_ground(cx, cz, IsleTileMapScript.Ground.GRASS)
		tile_map.set_path(cx, cz, IsleTileMapScript.PathKind.NONE)
		tile_map.set_chamfer(cx, cz, 255)
		for d4 in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var nx := cx + (d4 as Vector2i).x
			var nz := cz + (d4 as Vector2i).y
			if tile_map.is_freshwater_cell(nx, nz):
				var re_ac := reclassify_freshwater_component(tile_map, nx, nz)
				for rac in re_ac:
					dirty_set[rac] = true
		edits_count += 1
		var out_ac: Array[Vector2i] = []
		for k in dirty_set.keys():
			out_ac.append(k as Vector2i)
		return {"ok": true, "op": "fill_water", "cell": Vector2i(cx, cz), "new_ground": IsleTileMapScript.Ground.GRASS, "dirty_acres": out_ac}

	if g != IsleTileMapScript.Ground.GRASS:
		return {"ok": false, "reason": "cannot_carve_water"}

	# Check whether carving on a cliff edge (lv >= 2) creates a cliff waterfall!
	var is_wf_edge := false
	if lv >= 2:
		var eff_cm := tile_map.get_effective_chamfer_mask(cx, cz)
		var lower_drop_cnt := 0
		for d4 in [Vector2i(0, 1), Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, -1)]:
			var nx := cx + (d4 as Vector2i).x
			var nz := cz + (d4 as Vector2i).y
			if tile_map.in_bounds(nx, nz) and tile_map.get_height(nx, nz) == lv - 1:
				var ng := tile_map.get_ground(nx, nz)
				if ng in [IsleTileMapScript.Ground.GRASS, IsleTileMapScript.Ground.RIVER, IsleTileMapScript.Ground.POND, IsleTileMapScript.Ground.WATERFALL]:
					lower_drop_cnt += 1
		if lower_drop_cnt >= 1:
			if eff_cm != 0:
				return {"ok": false, "reason": "chamfered_cliff_cannot_waterfall"}
			is_wf_edge = true

	if designs != null and designs.has_method("erase_from_ground"):
		designs.call("erase_from_ground", cx, cz)
	tile_map.set_path(cx, cz, IsleTileMapScript.PathKind.NONE)
	tile_map.set_chamfer(cx, cz, 0 if is_wf_edge else 255)
	tile_map.set_ground(cx, cz, IsleTileMapScript.Ground.WATERFALL if is_wf_edge else IsleTileMapScript.Ground.RIVER)
	# Always reclassify connected freshwater component (even when carving a waterfall -> upgrades adjacent ponds to RIVER!)
	var re_ac2 := reclassify_freshwater_component(tile_map, cx, cz)
	for rac2 in re_ac2:
		dirty_set[rac2] = true
	edits_count += 1
	var out_ac2: Array[Vector2i] = []
	for k2 in dirty_set.keys():
		out_ac2.append(k2 as Vector2i)
	return {"ok": true, "op": "carve_waterfall" if is_wf_edge else "carve_water", "cell": Vector2i(cx, cz), "new_ground": tile_map.get_ground(cx, cz), "dirty_acres": out_ac2}


static func reclassify_freshwater_component(tile_map: IsleTileMapScript, start_x: int, start_z: int) -> Array[Vector2i]:
	## Bounded BFS (cap 512) reclassifying connected freshwater tiles as RIVER vs POND (feeds fishing habitats!).
	var dirty_acres: Dictionary = {}
	if not tile_map.is_freshwater_cell(start_x, start_z):
		return []
	var queue: Array[Vector2i] = [Vector2i(start_x, start_z)]
	var visited: Dictionary = {Vector2i(start_x, start_z): true}
	var comp: Array[Vector2i] = []
	var has_wf := false
	var touches_mouth := false
	var min_x := start_x; var max_x := start_x
	var min_z := start_z; var max_z := start_z
	var rms: Array = tile_map.landmarks.get("river_mouths", []) as Array

	var head := 0
	while head < queue.size() and comp.size() < BFS_WATER_LIMIT:
		var cur := queue[head]
		head += 1
		comp.append(cur)
		min_x = mini(min_x, cur.x); max_x = maxi(max_x, cur.x)
		min_z = mini(min_z, cur.y); max_z = maxi(max_z, cur.y)
		if tile_map.get_ground(cur.x, cur.y) == IsleTileMapScript.Ground.WATERFALL:
			has_wf = true
		for rm_v in rms:
			if rm_v is Array and (rm_v as Array).size() >= 2:
				if abs(cur.x - int((rm_v as Array)[0])) <= 2 and abs(cur.y - int((rm_v as Array)[1])) <= 2:
					touches_mouth = true
		for d4 in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var nxt := cur + (d4 as Vector2i)
			if not visited.has(nxt) and tile_map.in_bounds(nxt.x, nxt.y) and tile_map.is_freshwater_cell(nxt.x, nxt.y):
				visited[nxt] = true
				queue.append(nxt)

	var span := maxi(max_x - min_x + 1, max_z - min_z + 1)
	var target_g := IsleTileMapScript.Ground.RIVER if (touches_mouth or has_wf or (comp.size() >= 22 and span >= 7)) else IsleTileMapScript.Ground.POND
	for c in comp:
		if tile_map.get_ground(c.x, c.y) != IsleTileMapScript.Ground.WATERFALL and tile_map.get_ground(c.x, c.y) != target_g:
			tile_map.set_ground(c.x, c.y, target_g)
			dirty_acres[IsleTileMapScript.cell_to_acre(c.x, c.y)] = true
	var out: Array[Vector2i] = []
	for ak in dirty_acres.keys():
		out.append(ak as Vector2i)
	return out


func apply_cliff_at(
	cx: int,
	cz: int,
	raise_cliff: bool,
	tile_map: IsleTileMapScript,
	actor_cell: Vector2i = Vector2i(-999, -999),
	npc_cells: Array[Vector2i] = [],
	designs: Variant = null
) -> Dictionary:
	if not helmet_on:
		return {"ok": false, "reason": "helmet_off"}
	if not has_permit("permit_cliff"):
		return {"ok": false, "reason": "permit_required", "permit_id": "permit_cliff"}
	var op_name := "cliff_up" if raise_cliff else "cliff_down"
	var gchk := can_terraform_cell(op_name, cx, cz, tile_map, actor_cell, npc_cells)
	if not bool(gchk.get("ok", false)):
		return gchk

	var g := tile_map.get_ground(cx, cz)
	var lv := tile_map.get_height(cx, cz)

	if raise_cliff:
		if lv >= MAX_CLIFF_TIER:
			return {"ok": false, "reason": "max_cliff_tier_reached"}
		if g != IsleTileMapScript.Ground.GRASS or lv < 1:
			return {"ok": false, "reason": "must_be_inland_grass"}
		# For Tier 3 construction, require firm Tier-2 plateau support (no floating L3 spire over L1!)
		if lv == 2:
			var sup_cnt := 0
			for d4 in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				var nx := cx + (d4 as Vector2i).x
				var nz := cz + (d4 as Vector2i).y
				if tile_map.in_bounds(nx, nz) and tile_map.get_height(nx, nz) >= 2:
					sup_cnt += 1
			if sup_cnt < 2:
				return {"ok": false, "reason": "tier3_needs_plateau_support"}
		if designs != null and designs.has_method("erase_from_ground"):
			designs.call("erase_from_ground", cx, cz)
		tile_map.set_path(cx, cz, IsleTileMapScript.PathKind.NONE)
		tile_map.set_chamfer(cx, cz, 255)
		tile_map.set_height(cx, cz, lv + 1)
		edits_count += 1
		return {"ok": true, "op": "cliff_up", "cell": Vector2i(cx, cz), "new_height": lv + 1, "dirty_acres": compute_dirty_acres_with_halo(cx, cz)}

	# Demolish cliff (lv -> lv - 1)
	if lv <= 1:
		return {"ok": false, "reason": "already_base_tier"}
	if tile_map.is_water_cell(cx, cz):
		return {"ok": false, "reason": "water_retaining_wall"}
	for d4 in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
		var nx := cx + (d4 as Vector2i).x
		var nz := cz + (d4 as Vector2i).y
		if not tile_map.in_bounds(nx, nz):
			continue
		var nh := tile_map.get_height(nx, nz)
		if nh == lv and tile_map.is_water_cell(nx, nz):
			return {"ok": false, "reason": "water_retaining_wall"}
		if nh > lv:
			return {"ok": false, "reason": "upper_cliff_supported"}
	if designs != null and designs.has_method("erase_from_ground"):
		designs.call("erase_from_ground", cx, cz)
	tile_map.set_path(cx, cz, IsleTileMapScript.PathKind.NONE)
	tile_map.set_chamfer(cx, cz, 255)
	tile_map.set_height(cx, cz, lv - 1)
	edits_count += 1
	return {"ok": true, "op": "cliff_down", "cell": Vector2i(cx, cz), "new_height": lv - 1, "dirty_acres": compute_dirty_acres_with_halo(cx, cz)}


func apply_chamfer_toggle_at(
	cx: int,
	cz: int,
	corner_bit: int, # 1=NW, 2=NE, 4=SE, 8=SW (or 0 to auto-pick first eligible convex corner!)
	tile_map: IsleTileMapScript,
	actor_cell: Vector2i = Vector2i(-999, -999),
	npc_cells: Array[Vector2i] = []
) -> Dictionary:
	if not helmet_on:
		return {"ok": false, "reason": "helmet_off"}
	if not (has_permit("permit_cliff") or has_permit("permit_waterscaping")):
		return {"ok": false, "reason": "permit_required", "permit_id": "permit_cliff"}
	var gchk := can_terraform_cell("chamfer", cx, cz, tile_map, actor_cell, npc_cells)
	if not bool(gchk.get("ok", false)):
		return gchk
	if tile_map.get_ground(cx, cz) != IsleTileMapScript.Ground.GRASS:
		return {"ok": false, "reason": "must_be_grass"}

	var lv := tile_map.get_height(cx, cz)
	var drop_n := tile_map.get_height(cx, cz - 1) < lv or tile_map.is_water_cell(cx, cz - 1)
	var drop_s := tile_map.get_height(cx, cz + 1) < lv or tile_map.is_water_cell(cx, cz + 1)
	var drop_w := tile_map.get_height(cx - 1, cz) < lv or tile_map.is_water_cell(cx - 1, cz)
	var drop_e := tile_map.get_height(cx + 1, cz) < lv or tile_map.is_water_cell(cx + 1, cz)

	var eligible_mask := 0
	if drop_n and drop_w: eligible_mask |= 1
	if drop_n and drop_e: eligible_mask |= 2
	if drop_s and drop_e: eligible_mask |= 4
	if drop_s and drop_w: eligible_mask |= 8
	if eligible_mask == 0:
		return {"ok": false, "reason": "not_convex_corner"}

	var bit := corner_bit
	if not (bit in [1, 2, 4, 8]):
		for cb in [4, 8, 2, 1]:
			if (eligible_mask & cb) != 0:
				bit = cb
				break
	if (eligible_mask & bit) == 0:
		return {"ok": false, "reason": "corner_not_exposed"}

	# Materialize auto-chamfer (255) into explicit 0..15 bitmask, then flip the requested corner!
	var cur_raw := tile_map.get_chamfer(cx, cz)
	var cur_mask := (eligible_mask if cur_raw == 255 else (cur_raw & 15))
	var next_mask := (cur_mask ^ bit) & eligible_mask
	tile_map.set_chamfer(cx, cz, next_mask)
	edits_count += 1
	return {"ok": true, "op": "chamfer", "cell": Vector2i(cx, cz), "chamfer_mask": next_mask, "dirty_acres": compute_dirty_acres_with_halo(cx, cz)}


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


func validate_state(tile_map: IsleTileMapScript = null) -> Array[String]:
	var errs: Array[String] = _import_errors.duplicate()
	if not VALID_MODES.has(active_mode):
		errs.append("invalid_active_mode_%s" % active_mode)
	if selected_path_kind < 0 or selected_path_kind > 8:
		errs.append("invalid_selected_path_kind_%d" % selected_path_kind)
	if selected_design_slot < 0 or selected_design_slot >= 50:
		errs.append("invalid_selected_design_slot_%d" % selected_design_slot)
	if edits_count < 0:
		errs.append("negative_edits_count")
	var seen_p: Dictionary = {}
	for pid in unlocked_permits:
		if not VALID_PERMIT_IDS.has(pid):
			errs.append("unknown_permit_%s" % pid)
		elif seen_p.has(pid):
			errs.append("duplicate_permit_%s" % pid)
		seen_p[pid] = true
	if tile_map != null:
		for i in range(tile_map.height_arr.size()):
			var h := int(tile_map.height_arr[i])
			if h > MAX_CLIFF_TIER:
				errs.append("illegal_tier4_cell_%d" % i)
				break
	return errs


func to_dict() -> Dictionary:
	return {
		"helmet_on": helmet_on,
		"unlocked_permits": unlocked_permits.duplicate(),
		"active_mode": active_mode,
		"selected_path_kind": selected_path_kind,
		"selected_design_slot": selected_design_slot,
		"edits_count": edits_count,
	}


func from_dict(d: Dictionary) -> void:
	reset_fresh()
	if d.is_empty():
		return
	helmet_on = bool(d.get("helmet_on", false))
	active_mode = String(d.get("active_mode", "path"))
	selected_path_kind = _read_strict_int(d, "selected_path_kind", IsleTileMapScript.PathKind.STONE)
	selected_design_slot = _read_strict_int(d, "selected_design_slot", 0)
	edits_count = _read_strict_int(d, "edits_count", 0)
	var up_v: Variant = d.get("unlocked_permits", [])
	if up_v is Array:
		for pv in (up_v as Array):
			unlocked_permits.append(String(pv))
	else:
		_import_errors.append("invalid_unlocked_permits_type")
