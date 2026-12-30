extends RefCounted
class_name IsleBuildingSites
## Shared authoritative 4x3 facility building site registry & validator (Opus M5 §1.1 & §5 #4, hardened M7 P1-01).
## Prevents any building (Shop T1/T2, Tailor Site/Shop, Cafe, Houses) from blocking another storefront,
## bridge, ramp, player, NPC, OR deleting player-planted flowers/orchards/money trees!

const IsleTileMapScript = preload("res://scripts/isle/world/isle_tile_map.gd")

const BUILDING_KINDS: Array[String] = [
	"player_tent",
	"player_house",
	"villager_tent",
	"villager_house",
	"villager_plot",
	"housing_plot",
	"construction_site",
	"shop_t1",
	"shop_t2",
	"tailor_site",
	"tailor_shop",
	"campsite",
	"cafe_cabin",
]

const BUILDING_KIND_SET := {
	"player_tent": true,
	"player_house": true,
	"villager_tent": true,
	"villager_house": true,
	"villager_plot": true,
	"housing_plot": true,
	"construction_site": true,
	"shop_t1": true,
	"shop_t2": true,
	"tailor_site": true,
	"tailor_shop": true,
	"campsite": true,
	"cafe_cabin": true,
}

const WILD_TREE_KINDS: Array[String] = [
	"tree", "cedar", "fruit_tree", "hardwood_tree", "cedar_tree", "stump",
]

const WILD_GROUND_ITEM_IDS: Array[String] = [
	"tree_branch",
]


static func is_clearable_wild(ex: Dictionary) -> bool:
	## Strictly clears ONLY genuine wild world-gen foliage/weeds/twigs — NEVER player-bred flowers,
	## Lily-of-the-Valley, money trees, crops, player-planted trees, balloon gifts, bells, shaken furniture, or player-dropped items!
	if ex.is_empty():
		return false
	var ek := String(ex.get("kind", ""))
	if ek == "weed":
		return true
	if ek == "ground_item":
		if bool(ex.get("player_dropped", false)):
			return false
		return WILD_GROUND_ITEM_IDS.has(String(ex.get("item_id", "")))
	if WILD_TREE_KINDS.has(ek):
		if bool(ex.get("player_planted", false)):
			return false
		var pid := String(ex.get("id", ""))
		if pid.begins_with("tree_replant_") or pid.begins_with("sap_"):
			return false
		return true
	return false


static func extract_building_entries(
	tile_map: IsleTileMapScript,
	exclude_player_home: bool = false,
	exclude_placement_id: String = ""
) -> Array[Dictionary]:
	## Single-pass O(P) pre-extraction of <= 15 building placements with full metadata.
	## When exclude_placement_id is non-empty, only that exact placement id is excluded so
	## multiple player_house instances still validate adjacency against one another.
	var out: Array[Dictionary] = []
	if tile_map == null:
		return out
	var ex_pid := exclude_placement_id.strip_edges()
	for pk_key in tile_map.placements.keys():
		var pv: Variant = tile_map.placements[pk_key]
		if not (pv is Dictionary):
			continue
		var pd := pv as Dictionary
		var pk_kind := String(pd.get("kind", ""))
		if not BUILDING_KIND_SET.has(pk_kind):
			continue
		var pid := String(pd.get("id", pk_key)).strip_edges()
		if not ex_pid.is_empty():
			if pid == ex_pid:
				continue
		elif exclude_player_home and (pk_kind == "player_tent" or pk_kind == "player_house"):
			continue
		var cx := int(pd.get("cx", 0))
		var cz := int(pd.get("cz", 0))
		var bw := maxi(1, int(pd.get("w", 1)))
		var bh := maxi(1, int(pd.get("h", 1)))
		out.append({
			"id": pid,
			"kind": pk_kind,
			"rect": Rect2i(cx, cz, bw, bh),
			"cx": cx,
			"cz": cz,
			"w": bw,
			"h": bh,
			"on_plaza": bool(pd.get("on_plaza", false)),
			"placement": pd,
		})
	return out


static func extract_building_rects(
	tile_map: IsleTileMapScript,
	exclude_player_home: bool = false,
	exclude_placement_id: String = ""
) -> Array[Rect2i]:
	## Single-pass O(P) pre-extraction of <= 15 building rects for fast site scans (100x-500x speedup).
	var out: Array[Rect2i] = []
	for entry in extract_building_entries(tile_map, exclude_player_home, exclude_placement_id):
		out.append(entry["rect"] as Rect2i)
	return out


static func _can_place_4x3_with_rects(
	tile_map: IsleTileMapScript,
	cx: int,
	cz: int,
	plaza_apron: Rect2i,
	building_rects: Array[Rect2i],
	player_cell: Vector2i = Vector2i(-1, -1),
	allow_clear_foliage: bool = false,
	occupied_cells: Array[Vector2i] = []
) -> bool:
	if cx < 10 or cz < 10 or cx + 4 >= IsleTileMapScript.WIDTH - 10 or cz + 5 >= IsleTileMapScript.HEIGHT - 10:
		return false
	# Fail-fast O(1) center/corner grass & level elevation check before any rect/placement scans.
	var el: int = tile_map.get_height(cx, cz)
	if tile_map.get_ground(cx, cz) != IsleTileMapScript.Ground.GRASS:
		return false
	if tile_map.get_ground(cx + 3, cz + 2) != IsleTileMapScript.Ground.GRASS or tile_map.get_height(cx + 3, cz + 2) != el:
		return false
	# Never build on top of the player, active NPCs, or block the plaza front apron
	var site_with_porch := Rect2i(cx, cz, 4, 5)
	if plaza_apron.intersects(site_with_porch):
		return false
	if player_cell.x >= 0 and site_with_porch.has_point(player_cell):
		return false
	for occ in occupied_cells:
		if occ.x >= 0 and site_with_porch.has_point(occ):
			return false
	# Keep a clean perimeter + 4-tile south yard around ALL existing buildings/tents/plots/sites!
	var site_pad := Rect2i(cx - 2, cz - 2, 8, 9)
	for br in building_rects:
		if site_pad.intersects(br):
			return false
	for dz in range(3):
		for dx in range(4):
			var tx := cx + dx
			var tz := cz + dz
			if tile_map.get_ground(tx, tz) != IsleTileMapScript.Ground.GRASS:
				return false
			if tile_map.get_height(tx, tz) != el:
				return false
			if tile_map.get_path(tx, tz) != IsleTileMapScript.PathKind.NONE:
				return false
			if tile_map.is_bridge_cell(tx, tz) or not tile_map.get_ramp_at(tx, tz).is_empty():
				return false
			if tile_map.is_gatehouse_cell(tx, tz) or tile_map.is_plaza_curb_clearance_cell(tx, tz):
				return false
			if tile_map.has_any_voxel_block_in_cell(tx, tz):
				return false
			var ex := tile_map.get_any_placement_at(tx, tz)
			if not ex.is_empty():
				if not allow_clear_foliage or not is_clearable_wild(ex):
					return false
	# Ensure a spacious 2-tile walkable front lawn south of the storefront (also free of bridges/ramps/gatehouse!)
	for dz in [3, 4]:
		for dx in [0, 1, 2, 3]:
			var tx: int = cx + int(dx)
			var tz: int = cz + int(dz)
			if tile_map.is_bridge_cell(tx, tz) or not tile_map.get_ramp_at(tx, tz).is_empty():
				return false
			if tile_map.is_gatehouse_cell(tx, tz) or tile_map.has_low_voxel_block_in_cell(tx, tz):
				return false
			if tile_map.get_height(tx, tz) != el:
				return false
			if not tile_map.get_walkable_land(tx, tz):
				if not allow_clear_foliage:
					return false
				if tile_map.get_ground(tx, tz) != IsleTileMapScript.Ground.GRASS:
					return false
				var ex_p := tile_map.get_any_placement_at(tx, tz)
				if not is_clearable_wild(ex_p):
					return false
	return true


static func can_place_4x3(
	tile_map: IsleTileMapScript,
	cx: int,
	cz: int,
	player_cell: Vector2i = Vector2i(-1, -1),
	allow_clear_foliage: bool = false,
	occupied_cells: Array[Vector2i] = []
) -> bool:
	if tile_map == null:
		return false
	var po := tile_map.get_plaza_origin()
	var plaza_apron := Rect2i(po.x - 1, po.y - 1, 10, 8)
	var b_rects := extract_building_rects(tile_map, false)
	return _can_place_4x3_with_rects(tile_map, cx, cz, plaza_apron, b_rects, player_cell, allow_clear_foliage, occupied_cells)


static func find_site_4x3(
	tile_map: IsleTileMapScript,
	preferred_offsets: Array[Vector2i],
	player_cell: Vector2i = Vector2i(-1, -1),
	allow_clear_foliage: bool = false,
	occupied_cells: Array[Vector2i] = []
) -> Vector2i:
	if tile_map == null:
		return Vector2i(-1, -1)
	var po := tile_map.get_plaza_origin()
	var plaza_apron := Rect2i(po.x - 1, po.y - 1, 10, 8)
	var b_rects := extract_building_rects(tile_map, false)
	for off: Vector2i in preferred_offsets:
		var cx := po.x + off.x
		var cz := po.y + off.y
		if _can_place_4x3_with_rects(tile_map, cx, cz, plaza_apron, b_rects, player_cell, allow_clear_foliage, occupied_cells):
			return Vector2i(cx, cz)
	for cz in range(28, IsleTileMapScript.HEIGHT - 22):
		for cx in range(16, IsleTileMapScript.WIDTH - 20):
			if _can_place_4x3_with_rects(tile_map, cx, cz, plaza_apron, b_rects, player_cell, allow_clear_foliage, occupied_cells):
				return Vector2i(cx, cz)
	return Vector2i(-1, -1)


static func clear_front_porch_foliage(tile_map: IsleTileMapScript, cx: int, cz: int) -> Array[Dictionary]:
	## Clears ONLY verified wild foliage on the 2-tile south porch and returns removed records for atomic rollback!
	var removed: Array[Dictionary] = []
	if tile_map == null or tile_map.write_fence:
		return removed
	var seen: Dictionary = {}
	for dz in [3, 4]:
		for dx in range(0, 4):
			var p := tile_map.get_any_placement_at(cx + dx, cz + int(dz))
			if not is_clearable_wild(p):
				continue
			var pid := String(p.get("id", ""))
			if not pid.is_empty() and not seen.has(pid):
				seen[pid] = true
				var old := tile_map.remove_placement(pid)
				if not old.is_empty():
					removed.append(old)
	return removed
