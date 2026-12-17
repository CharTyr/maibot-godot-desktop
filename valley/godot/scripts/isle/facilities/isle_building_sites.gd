extends RefCounted
class_name IsleBuildingSites
## Shared authoritative 4x3 facility building site registry & validator (Opus M5 §1.1 & §5 #4).
## Prevents any building (Shop T1/T2, Tailor Site/Shop, Museum, Houses) from blocking another storefront!

const IsleTileMapScript = preload("res://scripts/isle/world/isle_tile_map.gd")

const BUILDING_KINDS: Array[String] = [
	"player_tent",
	"player_house",
	"villager_tent",
	"villager_house",
	"villager_plot",
	"museum_tent",
	"museum_building",
	"shop_t1",
	"shop_t2",
	"tailor_site",
	"tailor_shop",
	"campsite",
]


static func can_place_4x3(tile_map: IsleTileMapScript, cx: int, cz: int, player_cell: Vector2i = Vector2i(-1, -1)) -> bool:
	if tile_map == null:
		return false
	if cx < 10 or cz < 10 or cx + 4 >= IsleTileMapScript.WIDTH - 10 or cz + 4 >= IsleTileMapScript.HEIGHT - 10:
		return false
	# Never build on top of the player or block the plaza front apron
	var po := tile_map.get_plaza_origin()
	var plaza_apron := Rect2i(po.x - 1, po.y - 1, 10, 8)
	if plaza_apron.intersects(Rect2i(cx, cz, 4, 4)):
		return false
	if player_cell.x >= cx and player_cell.x < cx + 4 and player_cell.y >= cz and player_cell.y < cz + 4:
		return false
	# Keep a clean perimeter + 4-tile south yard around ALL existing buildings/tents!
	var site_pad := Rect2i(cx - 2, cz - 2, 8, 9)
	for pv in tile_map.placements.values():
		var pd := pv as Dictionary
		var pk := String(pd.get("kind", ""))
		if BUILDING_KINDS.has(pk):
			var br := Rect2i(int(pd.get("cx", 0)), int(pd.get("cz", 0)), maxi(1, int(pd.get("w", 1))), maxi(1, int(pd.get("h", 1))))
			if site_pad.intersects(br):
				return false
	var el: int = tile_map.get_height(cx, cz)
	for dz in range(3):
		for dx in range(4):
			if tile_map.get_ground(cx + dx, cz + dz) != IsleTileMapScript.Ground.GRASS:
				return false
			if tile_map.get_height(cx + dx, cz + dz) != el:
				return false
			if tile_map.get_path(cx + dx, cz + dz) != IsleTileMapScript.PathKind.NONE:
				return false
			if not tile_map.get_any_placement_at(cx + dx, cz + dz).is_empty():
				return false
	# Ensure a spacious 2-tile walkable front lawn south of the storefront
	for dz in [3, 4]:
		for dx in [0, 1, 2, 3]:
			if not tile_map.get_walkable_land(cx + dx, cz + dz):
				return false
			if tile_map.get_height(cx + dx, cz + dz) != el:
				return false
	return true


static func find_site_4x3(tile_map: IsleTileMapScript, preferred_offsets: Array[Vector2i], player_cell: Vector2i = Vector2i(-1, -1)) -> Vector2i:
	if tile_map == null:
		return Vector2i(-1, -1)
	var po := tile_map.get_plaza_origin()
	for off: Vector2i in preferred_offsets:
		var cx := po.x + off.x
		var cz := po.y + off.y
		if can_place_4x3(tile_map, cx, cz, player_cell):
			return Vector2i(cx, cz)
	for cz in range(28, IsleTileMapScript.HEIGHT - 22):
		for cx in range(16, IsleTileMapScript.WIDTH - 20):
			if can_place_4x3(tile_map, cx, cz, player_cell):
				return Vector2i(cx, cz)
	return Vector2i(-1, -1)


static func clear_front_porch_foliage(tile_map: IsleTileMapScript, cx: int, cz: int) -> void:
	if tile_map == null:
		return
	var to_rm: Array[String] = []
	for dz in [3, 4]:
		for dx in range(-1, 5):
			var p := tile_map.get_any_placement_at(cx + dx, cz + dz)
			var pk := String(p.get("kind", ""))
			if pk in ["tree", "cedar", "weed"]:
				var pid := String(p.get("id", ""))
				if not pid.is_empty() and not to_rm.has(pid):
					to_rm.append(pid)
	for pid in to_rm:
		tile_map.remove_placement(pid)
