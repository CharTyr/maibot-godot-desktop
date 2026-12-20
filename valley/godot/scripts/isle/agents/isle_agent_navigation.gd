extends RefCounted
## Destinations are resolved against current tiles and actors, never trusted client coordinates.
const Map = preload("res://scripts/isle/world/isle_tile_map.gd")
const Nav = preload("res://scripts/isle/world/isle_tile_nav.gd")


static func terrain(k: Node, c: Vector2i) -> String:
	if not Map.in_bounds(c.x, c.y):
		return "outside"
	var tm = k.tile_map
	if tm.is_boundary_ridge(c.x, c.y):
		return "mountain"
	if tm.is_bridge_cell(c.x, c.y):
		return "bridge"
	match tm.get_ground(c.x, c.y):
		Map.Ground.SEA:
			return "lake" if tm.is_lake() else "sea"
		Map.Ground.POND:
			return "pond"
		Map.Ground.RIVER:
			return "river"
	return "land" if tm.get_walkable_land(c.x, c.y) else "blocked"


static func shop_door(k: Node) -> Vector3:
	if bool(k.villagers.get("cabin_pending")) or not k.villagers.roster.has("starter_uchi"):
		var po: Vector2i = k.tile_map.get_plaza_origin()
		return k.tile_map.cell_center_world(po.x + 2, po.y + 3)
	var house: Array = k.villagers.roster.starter_uchi.house_cell
	if house.size() < 2 or int(house[0]) < 0:
		var po2: Vector2i = k.tile_map.get_plaza_origin()
		return k.tile_map.cell_center_world(po2.x + 2, po2.y + 3)
	var building: Dictionary = k.tile_map.get_placement_at(house[0], house[1])
	return k._find_building_front_door_pos(k.tile_map, house[0], house[1], int(building.get("w", 3)), int(building.get("h", 3)))


static func landmarks(k: Node) -> Dictionary:
	var out := {}
	var plaza: Vector2i = k.tile_map.get_plaza_origin() + Vector2i(3, 3)
	var dock: Vector2i = k.tile_map.get_airport_tile()
	for key in ["plaza", "dock"]:
		var goal: Vector2i = plaza if key == "plaza" else dock
		for i in 7:
			var cell := goal + (Vector2i.UP if key == "dock" else Vector2i.DOWN) * i
			if k.tile_nav.is_walkable(cell.x, cell.y):
				out[key] = [cell.x, cell.y]
				break
	var front := shop_door(k)
	var door := Map.world_to_cell(front.x, front.z)
	out.shop = [door.x, door.y]
	var home: Vector2i = k.onboarding.player_tent_cell
	if home.x >= 0:
		var porch: Vector3 = k.hero_life.home_door(k)
		door = Map.world_to_cell(porch.x, porch.z)
		out.home = [door.x, door.y]
	return out


static func describe(k: Node, here: Vector2i) -> Dictionary:
	var rows := []
	var symbols := {"outside": " ", "mountain": "^", "lake": "~", "sea": "~", "pond": "o",
		"river": "=", "bridge": "+", "blocked": "#", "land": "."}
	for z in range(-6, 7):
		var line := ""
		for x in range(-6, 7):
			line += "@" if x == 0 and z == 0 else symbols[terrain(k, here + Vector2i(x, z))]
		rows.append(line)
	return {"cell_m": Map.TILE_SIZE_M, "bounds": [0, 0, Map.WIDTH - 1, Map.HEIGHT - 1], "landmarks": landmarks(k),
		"origin": [here.x - 6, here.y - 6], "rows": rows,
		"legend": "左上起，向右 x 增，向下 z 增。@自己 .陆地 +桥 ~湖海 o池塘 =河 ^山 #障碍 空格越界"}


static func _shore(k: Node, here: Vector2i) -> Dictionary:
	# Breadth first over traversable edges, so cliffs and walls cannot hide a shorter usable bank.
	var queue: Array[Vector2i] = [here]
	var seen := {here: true}
	var index := 0
	while index < queue.size():
		var stand := queue[index]
		index += 1
		for side in Nav.DIRS_4:
			var next: Vector2i = stand + side
			if not Map.in_bounds(next.x, next.y) or seen.has(next):
				continue
			if k.tile_map.get_ground(next.x, next.y) == Map.Ground.SEA and not k.tile_map.is_boundary_ridge(next.x, next.y):
				return {"ok": true, "cell": stand, "water": [next.x, next.y]}
			if k.tile_nav.is_walkable(next.x, next.y) and not Nav.can_step_between_cells(k.tile_map, stand, next).is_empty():
				queue.append(next)
				seen[next] = true
	return {"ok": false, "reason": "no_reachable_shore"}


static func destination(k: Node, args: Dictionary, coords: Dictionary) -> Dictionary:
	var here: Vector2i = k.get_player_cell()
	var name = args.get("destination", "")
	if not name is String or not args.get("pid", "") is String or not coords.ok:
		return {"ok": false, "reason": "invalid_params"}
	if int(not name.is_empty()) + int(args.has("pid")) + int(coords.mode == "explicit") != 1:
		return {"ok": false, "reason": "choose_one_destination"}
	if coords.mode == "explicit":
		var cell := Vector2i(coords.cx, coords.cz)
		if not k.tile_nav.is_walkable(cell.x, cell.y):
			return {"ok": false, "reason": "invalid_target_cell", "terrain": terrain(k, cell)}
		return {"ok": true, "cell": cell}
	if args.has("pid"):
		for target in k.hero_life.targets(k):
			if target.pid == args.pid:
				return {"ok": true, "cell": Vector2i(target.stand_x, target.stand_z)}
		return {"ok": false, "reason": "target_changed"}
	if name == "fishing_spot":
		for target in k.hero_life.fishing_spots(k):
			var bank := Vector2i(target.stand_x, target.stand_z)
			if k.tile_nav.find_path_cells(here, bank).ok:
				return {"ok": true, "cell": bank, "water": [target.x, target.z], "shadow": true}
	if name in ["shore", "fishing_spot"]:
		var coast := _shore(k, here)
		coast.shadow = false
		return coast
	if name == "manager":
		var actor = k.world_props.get_npc_actor("starter_uchi")
		if actor != null and actor.is_visible_in_tree():
			var pos := Map.world_to_cell(actor.position.x, actor.position.z)
			var shortest := 1 << 30
			var best: Vector2i
			for dir in Nav.DIRS_4:
				var path: Dictionary = k.tile_nav.find_path_cells(here, pos + dir)
				if path.ok and path.cells.size() < shortest:
					shortest = path.cells.size()
					best = pos + dir
			if shortest < 1 << 30:
				return {"ok": true, "cell": best, "face": pos}
		return {"ok": false, "reason": "manager_not_nearby"}
	var doors := landmarks(k)
	if doors.has(name):
		return {"ok": true, "cell": Vector2i(doors[name][0], doors[name][1])}
	return {"ok": false, "reason": "unknown_destination"}
