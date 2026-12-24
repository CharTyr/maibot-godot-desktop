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


static func _has_placed_partner_cabin(k: Node) -> bool:
	if k == null or k.villagers == null or bool(k.villagers.get("cabin_pending")):
		return false
	if not k.villagers.roster.has("starter_uchi"):
		return false
	var house: Array = k.villagers.roster.starter_uchi.get("house_cell", [-1, -1])
	return house.size() >= 2 and int(house[0]) >= 0 and int(house[1]) >= 0


static func shop_door(k: Node) -> Vector3:
	if not _has_placed_partner_cabin(k):
		var po: Vector2i = k.tile_map.get_plaza_origin()
		return k.tile_map.cell_center_world(po.x + 2, po.y + 3)
	var house: Array = k.villagers.roster.starter_uchi.house_cell
	var building: Dictionary = k.tile_map.get_placement_at(int(house[0]), int(house[1]))
	return k._find_building_front_door_pos(k.tile_map, int(house[0]), int(house[1]), int(building.get("w", 3)), int(building.get("h", 3)))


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
	if _has_placed_partner_cabin(k):
		var front := shop_door(k)
		var door := Map.world_to_cell(front.x, front.z)
		out.shop = [door.x, door.y]
		out.partner_cabin = [door.x, door.y]
	else:
		var pcab: Vector2i = k.tile_map.get_plaza_cabin_cell()
		for dz in range(3, 7):
			var stand_c := Vector2i(pcab.x + 1, pcab.y + dz)
			if k.tile_nav.is_walkable(stand_c.x, stand_c.y):
				out.partner_cabin_plaza = [stand_c.x, stand_c.y]
				break
	var po_wb: Vector2i = k.tile_map.get_plaza_origin() + Vector2i(5, 2)
	if k.tile_nav.is_walkable(po_wb.x, po_wb.y):
		out.diy_workbench = [po_wb.x, po_wb.y]
	var home: Vector2i = k.onboarding.player_tent_cell
	if home.x >= 0:
		var porch: Vector3 = k.hero_life.home_door(k)
		var hdoor := Map.world_to_cell(porch.x, porch.z)
		out.home = [hdoor.x, hdoor.y]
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
	# Breadth first over traversable edges using flat typed arrays (zero Dict/Vector2i churn).
	if not Map.in_bounds(here.x, here.y):
		return {"ok": false, "reason": "no_reachable_shore"}
	var w := Map.WIDTH
	var h := Map.HEIGHT
	var seen := PackedByteArray()
	seen.resize(w * h)
	var queue := PackedInt32Array()
	queue.resize(w * h)
	var q_head := 0
	var q_tail := 0
	var start_idx := here.y * w + here.x
	seen[start_idx] = 1
	queue[q_tail] = start_idx
	q_tail += 1
	while q_head < q_tail:
		var cur_idx := queue[q_head]
		q_head += 1
		var sx := cur_idx % w
		var sz := cur_idx / w
		var stand := Vector2i(sx, sz)
		var stand_h: int = int(k.tile_map.get_height(sx, sz))
		for side in Nav.DIRS_4:
			var nx: int = sx + int(side.x)
			var nz: int = sz + int(side.y)
			if nx < 0 or nx >= w or nz < 0 or nz >= h:
				continue
			var n_idx: int = nz * w + nx
			if seen[n_idx] != 0:
				continue
			if k.tile_map.get_ground(nx, nz) == Map.Ground.SEA and not k.tile_map.is_boundary_ridge(nx, nz):
				var water_h: int = int(k.tile_map.get_height(nx, nz))
				if stand_h <= 1 and absi(stand_h - water_h) <= 1:
					return {"ok": true, "cell": stand, "water": [nx, nz]}
				continue
			var next := Vector2i(nx, nz)
			if k.tile_nav.is_walkable(nx, nz) and not Nav.can_step_between_cells(k.tile_map, stand, next).is_empty():
				seen[n_idx] = 1
				queue[q_tail] = n_idx
				q_tail += 1
	return {"ok": false, "reason": "no_reachable_shore"}


static func _is_harbor_gate_apron(k: Node, c: Vector2i) -> bool:
	var dock: Vector2i = k.tile_map.get_airport_tile()
	return absi(c.x - dock.x) <= 1 and c.y >= dock.y - 3 and c.y <= dock.y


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
			if k.tile_nav.are_cells_connected(here, bank):
				return {"ok": true, "cell": bank, "water": [target.x, target.z], "shadow": true}
	if name in ["shore", "fishing_spot"]:
		var coast := _shore(k, here)
		if bool(coast.get("ok", false)):
			coast.shadow = false
		return coast
	if name == "manager":
		var actor = k.world_props.get_npc_actor("starter_uchi") if k.world_props != null else null
		var actor_visible: bool = is_instance_valid(actor) and bool(actor.is_visible_in_tree())
		var need_emerge := false
		var target_pos := Vector2i(-1, -1)
		if actor_visible:
			target_pos = Map.world_to_cell(actor.position.x, actor.position.z)
		elif k.autonomy != null and k.autonomy.is_partner_in_cabin("starter_uchi") and k.autonomy.get_partner_cabin_room("starter_uchi") == "main" and not k.mystery_tour.is_active and _has_placed_partner_cabin(k):
			# Only emerge partner during daytime main-room duty, and ONLY after verifying porch reachability!
			var porch_c: Vector2i = k.autonomy.resolve_cabin_porch_cell(k.villagers, k.tile_map, k.tile_nav, "starter_uchi")
			if porch_c.x >= 0:
				target_pos = porch_c
				need_emerge = true
		if target_pos.x >= 0 and Map.in_bounds(target_pos.x, target_pos.y):
			var target_h: int = int(k.tile_map.get_height(target_pos.x, target_pos.y))
			var space: PhysicsDirectSpaceState3D = null
			if k.player_actor != null and k.player_actor.is_inside_tree() and k.player_actor.get_world_3d() != null:
				space = k.player_actor.get_world_3d().direct_space_state
			var manager_cands: Array = []
			for dz in range(-2, 3):
				for dx in range(-2, 3):
					if dx == 0 and dz == 0:
						continue
					if float(dx * dx + dz * dz) > 5.29: # 2.3^2
						continue
					var cand := target_pos + Vector2i(dx, dz)
					if not Map.in_bounds(cand.x, cand.y) or not k.tile_nav.is_walkable(cand.x, cand.y):
						continue
					if k.tile_map.get_height(cand.x, cand.y) != target_h:
						continue
					if space != null and not ValleyPhysicsContract._is_capsule_free_at(space, k.tile_map.cell_center_world(cand.x, cand.y), 0.42, 1.76):
						continue
					var ring := maxi(absi(dx), absi(dz))
					var ring_pen := 0.0 if (absi(dx) + absi(dz) == 1) else (3.0 if ring == 1 else 6.0)
					manager_cands.append({"cell": cand, "bias": ring_pen})
			var multi_res: Dictionary = k.tile_nav.find_path_to_any_cell(here, manager_cands)
			if bool(multi_res.get("ok", false)):
				if need_emerge:
					k.autonomy.emerge_partner_from_cabin("starter_uchi", k.world_props, 45.0)
				return {"ok": true, "cell": multi_res["goal_cell"] as Vector2i, "face": target_pos}
		return {"ok": false, "reason": "manager_not_nearby"}
	if name in ["shop", "partner_cabin"] and bool(k.villagers.get("cabin_pending")):
		return {"ok": false, "reason": "cabin_pending"}
	var doors := landmarks(k)
	if doors.has(name):
		return {"ok": true, "cell": Vector2i(doors[name][0], doors[name][1])}
	return {"ok": false, "reason": "unknown_destination"}
