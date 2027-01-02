extends RefCounted
## Destinations are resolved against current tiles and actors, never trusted client coordinates.
const Map = preload("res://scripts/isle/world/isle_tile_map.gd")
const Nav = preload("res://scripts/isle/world/isle_tile_nav.gd")


static func _active_map(k: Node):
	if k == null:
		return null
	if k.has_method("_active_outdoor_map"):
		return k.call("_active_outdoor_map")
	return k.get("tile_map")


static func _active_nav(k: Node):
	if k == null:
		return null
	if k.has_method("_active_outdoor_nav"):
		return k.call("_active_outdoor_nav")
	return k.get("tile_nav")


static func _is_stay_behind(k: Node, cid: String) -> bool:
	if k == null:
		return false
	var away := (k.has_method("is_on_harbor") and bool(k.call("is_on_harbor"))) or (k.has_method("is_visiting_home") and bool(k.call("is_visiting_home")))
	if not away:
		return false
	var key := cid.strip_edges().to_lower()
	if key.is_empty():
		key = "clover"
	return not (k.has_method("is_traveling_resident") and bool(k.call("is_traveling_resident", key)))


static func _is_traveler_on_harbor(k: Node, cid: String) -> bool:
	if k == null or not (k.has_method("is_on_harbor") and bool(k.call("is_on_harbor"))):
		return false
	var key := cid.strip_edges().to_lower()
	if key.is_empty():
		key = "clover"
	return bool(k.call("is_traveling_resident", key)) if k.has_method("is_traveling_resident") else (key == "clover")


static func _is_traveler_visiting_home(k: Node, cid: String) -> bool:
	if k == null or not (k.has_method("is_visiting_home") and bool(k.call("is_visiting_home"))):
		return false
	var key := cid.strip_edges().to_lower()
	if key.is_empty():
		key = "clover"
	return bool(k.call("is_traveling_resident", key)) if k.has_method("is_traveling_resident") else (key == "clover")


static func terrain(k: Node, c: Vector2i, cid: String = "clover") -> String:
	if not Map.in_bounds(c.x, c.y):
		return "outside"
	var tm = _resident_map(k, cid)
	if tm == null:
		return "outside"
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


static func _has_placed_partner_cabin(k: Node, cid: String = "clover") -> bool:
	if k == null:
		return false
	var vil: Variant = k.call("get_main_module", "villagers") if (_is_stay_behind(k, cid) and k.has_method("get_main_module")) else k.villagers
	if vil == null or bool(vil.get("cabin_pending")):
		return false
	if not vil.roster.has("starter_uchi"):
		return false
	var house: Array = vil.roster.starter_uchi.get("house_cell", [-1, -1])
	return house.size() >= 2 and int(house[0]) >= 0 and int(house[1]) >= 0


static func shop_door(k: Node, cid: String = "clover") -> Vector3:
	var tm: Variant = _resident_map(k, cid)
	if tm == null:
		tm = k.tile_map
	var vil: Variant = k.call("get_main_module", "villagers") if (_is_stay_behind(k, cid) and k.has_method("get_main_module")) else k.villagers
	if not _has_placed_partner_cabin(k, cid):
		var po: Vector2i = tm.get_plaza_origin()
		return tm.cell_center_world(po.x + 2, po.y + 3)
	var house: Array = vil.roster.starter_uchi.house_cell
	var building: Dictionary = tm.get_placement_at(int(house[0]), int(house[1]))
	return k._find_building_front_door_pos(tm, int(house[0]), int(house[1]), int(building.get("w", 3)), int(building.get("h", 3)))


static func landmarks(k: Node, cid: String = "clover") -> Dictionary:
	var out := {}
	if _is_traveler_on_harbor(k, cid):
		var amap = _active_map(k)
		var anav = _active_nav(k)
		if amap == null or anav == null:
			return out
		var h_plaza := Vector2i(56, 60)
		var h_dock: Vector2i = amap.get_airport_tile()
		for key in ["plaza", "dock"]:
			var goal: Vector2i = h_plaza if key == "plaza" else h_dock
			for i in 7:
				var cell := goal + (Vector2i.UP if key == "dock" else Vector2i.DOWN) * i
				if anav.is_walkable(cell.x, cell.y):
					out[key] = [cell.x, cell.y]
					break
		var hb_bld_v: Variant = amap.landmarks.get("harbor_buildings", [])
		if hb_bld_v is Array:
			for bv in (hb_bld_v as Array):
				if not (bv is Dictionary):
					continue
				var binfo := bv as Dictionary
				var bk := String(binfo.get("id", "")).strip_edges()
				if bk.is_empty():
					continue
				var cand_arr: Variant = binfo.get("door_cell", binfo.get("stand_cell", []))
				if cand_arr is Array and (cand_arr as Array).size() >= 2:
					var bc := Vector2i(int((cand_arr as Array)[0]), int((cand_arr as Array)[1]))
					if anav.is_walkable(bc.x, bc.y):
						out[bk] = [bc.x, bc.y]
		elif hb_bld_v is Dictionary:
			var hb_bld := hb_bld_v as Dictionary
			for bk in ["harbor_cafe", "harbor_clock_tower", "harbor_port_arch", "harbor_hill_pavilion", "harbor_grand_lighthouse"]:
				if not hb_bld.has(bk):
					continue
				var binfo := hb_bld[bk] as Dictionary
				var cand_arr: Variant = binfo.get("door_cell", binfo.get("stand_cell", []))
				if cand_arr is Array and (cand_arr as Array).size() >= 2:
					var bc := Vector2i(int((cand_arr as Array)[0]), int((cand_arr as Array)[1]))
					if anav.is_walkable(bc.x, bc.y):
						out[bk] = [bc.x, bc.y]
		if anav.is_walkable(56, 58):
			out["harbor_photo_stage"] = [56, 58]
		return out
	## R4-08: Mystery Tour uses `tour_map` / `tour_nav` landmarks — NEVER main-island coordinates!
	if k != null and k.get("mystery_tour") != null and bool(k.mystery_tour.is_active):
		var tmap = k.mystery_tour.tour_map
		var tnav = k.mystery_tour.tour_nav
		if tmap == null or tnav == null:
			return out
		var tdock: Vector2i = tmap.get_airport_tile()
		for i in 7:
			var dcell := tdock + Vector2i.UP * i
			if tnav.is_walkable(dcell.x, dcell.y):
				out["dock"] = [dcell.x, dcell.y]
				break
		var tplaza: Vector2i = tmap.get_plaza_origin() + Vector2i(3, 3)
		for i in 7:
			var pcell := tplaza + Vector2i.DOWN * i
			if tnav.is_walkable(pcell.x, pcell.y):
				out["plaza"] = [pcell.x, pcell.y]
				break
		return out
	var tm_l: Variant = _resident_map(k, cid)
	var nav_l: Variant = _resident_nav(k, cid)
	if tm_l == null or nav_l == null:
		return out
	var plaza: Vector2i = tm_l.get_plaza_origin() + Vector2i(3, 3)
	var dock: Vector2i = tm_l.get_airport_tile()
	for key in ["plaza", "dock"]:
		var goal: Vector2i = plaza if key == "plaza" else dock
		for i in 7:
			var cell := goal + (Vector2i.UP if key == "dock" else Vector2i.DOWN) * i
			if nav_l.is_walkable(cell.x, cell.y):
				out[key] = [cell.x, cell.y]
				break
	if _has_placed_partner_cabin(k, cid):
		var front := shop_door(k, cid)
		var door := Map.world_to_cell(front.x, front.z)
		out.shop = [door.x, door.y]
		out.partner_cabin = [door.x, door.y]
	else:
		var pcab: Vector2i = tm_l.get_plaza_cabin_cell()
		for dz in range(3, 7):
			var stand_c := Vector2i(pcab.x + 1, pcab.y + dz)
			if nav_l.is_walkable(stand_c.x, stand_c.y):
				out.partner_cabin_plaza = [stand_c.x, stand_c.y]
				break
	var po_wb: Vector2i = tm_l.get_plaza_origin() + Vector2i(5, 2)
	if nav_l.is_walkable(po_wb.x, po_wb.y):
		out.diy_workbench = [po_wb.x, po_wb.y]
	var eff_cid := cid.strip_edges().to_lower()
	if eff_cid.is_empty():
		eff_cid = "clover"
	var hdoor := Vector2i(-1, -1)
	if _is_traveler_visiting_home(k, eff_cid):
		for pv in tm_l.placements.values():
			if pv is Dictionary and String((pv as Dictionary).get("kind", "")) in ["player_house", "player_tent"]:
				var pd := pv as Dictionary
				var hc_g := Vector2i(int(pd.get("cx", 0)) + int(pd.get("w", 3)) / 2, int(pd.get("cz", 0)) + int(pd.get("h", 3)))
				if nav_l.is_walkable(hc_g.x, hc_g.y):
					hdoor = hc_g
					break
	elif k != null and k.has_method("get_resident_home_id") and k.has_method("get_home_door_cell"):
		var own_hid := String(k.call("get_resident_home_id", eff_cid)).strip_edges()
		if not own_hid.is_empty():
			hdoor = k.call("get_home_door_cell", own_hid) as Vector2i
	if hdoor.x >= 0:
		out.home = [hdoor.x, hdoor.y]
	elif not _is_traveler_visiting_home(k, eff_cid):
		var home: Vector2i = k.onboarding.player_tent_cell
		if home.x >= 0:
			var porch: Vector3 = k.hero_life.home_door(k)
			var hd2 := Map.world_to_cell(porch.x, porch.z)
			out.home = [hd2.x, hd2.y]
	return out


static func describe(k: Node, here: Vector2i, cid: String = "clover") -> Dictionary:
	var rows := []
	var symbols := {"outside": " ", "mountain": "^", "lake": "~", "sea": "~", "pond": "o",
		"river": "=", "bridge": "+", "blocked": "#", "land": "."}
	for z in range(-6, 7):
		var line := ""
		for x in range(-6, 7):
			line += "@" if x == 0 and z == 0 else symbols[terrain(k, here + Vector2i(x, z), cid)]
		rows.append(line)
	return {"cell_m": Map.TILE_SIZE_M, "bounds": [0, 0, Map.WIDTH - 1, Map.HEIGHT - 1], "landmarks": landmarks(k, cid),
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


static func _resident_here_cell(k: Node, cid: String) -> Vector2i:
	## R2-T.3 / R4-08 / R6-03 / Phase 4B: `here` is computed from THIS resident's authoritative outdoor cell:
	## - Resident indoors in `indoor_world` -> that home's outdoor door cell (NEVER indoor stage local coords!)
	## - Partner in main-island cabin -> cabin porch cell
	## - Partner visiting `home:player` -> player's home door cell
	## - Otherwise -> resident's outdoor body on THIS resident's active outdoor map
	var key := String(cid).strip_edges().to_lower()
	if key.is_empty():
		key = "clover"
	var on_tour := k.get("mystery_tour") != null and bool(k.mystery_tour.is_active)
	var is_away := (k.has_method("is_on_harbor") and bool(k.call("is_on_harbor"))) or (k.has_method("is_visiting_home") and bool(k.call("is_visiting_home")))
	var is_traveler := is_away and (bool(k.call("is_traveling_resident", key)) if k.has_method("is_traveling_resident") else (key == "clover"))
	if is_traveler:
		return k.get_player_cell()
	var stay_behind := is_away and not is_traveler
	if not on_tour and k.get("indoor_world") != null and bool(k.indoor_world.is_indoors(key)):
		var hid: String = String(k.indoor_world.get_home_id(key))
		if k.has_method("get_home_door_cell"):
			var h_dc: Vector2i = k.call("get_home_door_cell", hid) as Vector2i
			if h_dc.x >= 0:
				return h_dc
	if stay_behind:
		var aut_sb: Variant = k.get("autonomy")
		var tm_sb: Variant = _resident_map(k, key)
		var nav_sb: Variant = _resident_nav(k, key)
		var vil_sb: Variant = k.call("get_main_module", "villagers") if k.has_method("get_main_module") else k.get("villagers")
		var is_mgr_sb: bool = bool(k.call("is_shop_manager", key)) if k.has_method("is_shop_manager") else (key == "starter_uchi")
		if is_mgr_sb and aut_sb != null:
			if aut_sb.has_method("is_partner_in_cabin") and bool(aut_sb.call("is_partner_in_cabin", key)) and aut_sb.has_method("resolve_cabin_porch_cell") and tm_sb != null:
				var porch_sb: Vector2i = aut_sb.call("resolve_cabin_porch_cell", vil_sb, tm_sb, nav_sb, key)
				if porch_sb.x >= 0:
					return porch_sb
		var sb_v: Variant = k.call("get_stay_behind_actor", key) if k.has_method("get_stay_behind_actor") else null
		if sb_v is ValleyResidentActor and is_instance_valid(sb_v):
			var sba := sb_v as ValleyResidentActor
			return Map.world_to_cell(sba.current_anchor_pos.x, sba.current_anchor_pos.z)
	if key == "clover" or not k.has_method("get_resident_actor"):
		return k.get_player_cell()
	var aut: Variant = k.get("autonomy")
	var tm: Variant = _resident_map(k, key)
	var nav: Variant = _resident_nav(k, key)
	var is_manager: bool = bool(k.call("is_shop_manager", key)) if k.has_method("is_shop_manager") else (key == "starter_uchi")
	if is_manager and (not on_tour) and aut != null:
		if aut.has_method("is_partner_in_cabin") and bool(aut.call("is_partner_in_cabin", key)) and aut.has_method("resolve_cabin_porch_cell") and tm != null:
			var porch: Vector2i = aut.call("resolve_cabin_porch_cell", k.get("villagers"), tm, nav, key)
			if porch.x >= 0:
				return porch
		if aut.has_method("is_partner_visiting_home") and bool(aut.call("is_partner_visiting_home", key)):
			if k.has_method("resolve_home_door_cell"):
				var hc_k: Vector2i = k.call("resolve_home_door_cell", key) as Vector2i
				if hc_k.x >= 0:
					return hc_k
			if k.get("hero_life") != null and tm != null:
				var hdoor: Vector3 = k.hero_life.home_door(k)
				var hc: Vector2i = Map.world_to_cell(hdoor.x, hdoor.z)
				if bool(tm.call("in_bounds", hc.x, hc.y)):
					return hc
	var out_v: Variant = k.call("_outdoor_resident_actor", key) if k.has_method("_outdoor_resident_actor") else k.call("get_resident_actor", key)
	var act: ValleyResidentActor = out_v as ValleyResidentActor if (out_v != null and is_instance_valid(out_v)) else null
	if act != null and act.is_inside_tree():
		return Map.world_to_cell(act.current_anchor_pos.x, act.current_anchor_pos.z)
	return k.get_player_cell()


static func _resident_map(k: Node, cid: String):
	if k == null:
		return null
	if k.has_method("_active_outdoor_map_for"):
		return k.call("_active_outdoor_map_for", cid)
	return k.get("tile_map")


static func _resident_nav(k: Node, cid: String):
	if k == null:
		return null
	if k.has_method("_active_outdoor_nav_for"):
		return k.call("_active_outdoor_nav_for", cid)
	return k.get("tile_nav")


static func _resident_pid_target(k: Node, cid: String, pid_s: String, here: Vector2i) -> Dictionary:
	## R3-17: a NON-Clover resident resolves `pid` from ITS OWN active map / nav, relative to ITS
	## OWN cell - never through `hero_life.targets(k)`, which filters by Clover's 32-tile radius,
	## pockets, tools and stamina.
	var tm = _resident_map(k, cid)
	var nav = _resident_nav(k, cid)
	if tm == null or nav == null:
		return {"ok": false, "reason": "resident_not_in_scene"}
	if not tm.placements.has(pid_s):
		return {"ok": false, "reason": "target_changed"}
	var pl: Dictionary = tm.placements[pid_s] as Dictionary
	var cx := int(pl.get("cx", 0))
	var cz := int(pl.get("cz", 0))
	var w := maxi(1, int(pl.get("w", 1)))
	var h := maxi(1, int(pl.get("h", 1)))
	var best := Vector2i(-1, -1)
	var best_cost := -1
	for dz in range(-1, h + 1):
		for dx in range(-1, w + 1):
			if dx >= 0 and dx < w and dz >= 0 and dz < h:
				continue
			var c := Vector2i(cx + dx, cz + dz)
			if not bool(tm.call("in_bounds", c.x, c.y)) or not bool(nav.call("is_walkable", c.x, c.y)):
				continue
			var cost := (c.x - here.x) * (c.x - here.x) + (c.y - here.y) * (c.y - here.y)
			if best.x >= 0 and cost >= best_cost:
				continue
			if not bool(nav.call("find_path_cells", here, c).get("ok", false)):
				continue
			best = c
			best_cost = cost
	if best.x < 0:
		return {"ok": false, "reason": "unreachable"}
	return {"ok": true, "cell": best}


static func _find_resident_approach_cell(k: Node, walker_cid: String, target_cid: String, here: Vector2i) -> Dictionary:
	var tm = _resident_map(k, walker_cid)
	var nav = _resident_nav(k, walker_cid)
	if tm == null or nav == null:
		return {"ok": false, "reason": "resident_not_in_scene"}
	var stay_behind := _is_stay_behind(k, walker_cid)
	var target_pos := Vector2i(-1, -1)
	var need_emerge := false
	var partner_in_cabin_main := false
	if stay_behind:
		# Stay-behind main-island residents must NEVER read Harbor/guest world_props or player_actor!
		if k.has_method("is_traveling_resident") and bool(k.call("is_traveling_resident", target_cid)):
			return {"ok": false, "reason": "manager_not_nearby" if target_cid == "starter_uchi" else "resident_not_nearby"}
		var sb_v: Variant = k.call("get_stay_behind_actor", target_cid) if k.has_method("get_stay_behind_actor") else null
		if sb_v is Node3D and is_instance_valid(sb_v):
			var sb_pos: Vector3 = sb_v.get("current_anchor_pos") as Vector3 if sb_v.get("current_anchor_pos") is Vector3 else (sb_v as Node3D).position
			target_pos = Map.world_to_cell(sb_pos.x, sb_pos.z)
		elif target_cid == "starter_uchi" and k.autonomy != null and k.autonomy.is_partner_in_cabin("starter_uchi") and k.autonomy.get_partner_cabin_room("starter_uchi") == "main":
			var main_vil: Variant = k.call("get_main_module", "villagers") if k.has_method("get_main_module") else k.get("villagers")
			var porch_sb: Vector2i = k.autonomy.resolve_cabin_porch_cell(main_vil, tm, nav, "starter_uchi")
			if porch_sb.x >= 0:
				target_pos = porch_sb
				partner_in_cabin_main = true
	elif target_cid == "clover":
		var pa: Variant = k.get("player_actor")
		if is_instance_valid(pa) and bool((pa as Node3D).is_visible_in_tree()):
			var pa_pos: Vector3 = pa.get("current_anchor_pos") as Vector3 if pa.get("current_anchor_pos") is Vector3 else (pa as Node3D).position
			target_pos = Map.world_to_cell(pa_pos.x, pa_pos.z)
	else:
		var actor = k.world_props.get_npc_actor(target_cid) if k.world_props != null else null
		var actor_visible: bool = is_instance_valid(actor) and bool(actor.is_visible_in_tree())
		if actor_visible:
			var a_pos: Vector3 = actor.get("current_anchor_pos") as Vector3 if actor.get("current_anchor_pos") is Vector3 else (actor as Node3D).position
			target_pos = Map.world_to_cell(a_pos.x, a_pos.z)
		elif target_cid == "starter_uchi":
			partner_in_cabin_main = k.autonomy != null and k.autonomy.is_partner_in_cabin("starter_uchi") and k.autonomy.get_partner_cabin_room("starter_uchi") == "main" and not k.mystery_tour.is_active and _has_placed_partner_cabin(k)
			var partner_autonomous: bool = (k.autonomy == null or k.autonomy.get_owner("starter_uchi") == "autonomy") and not (k.has_method("is_resident_ai_online_fast") and bool(k.call("is_resident_ai_online_fast", "starter_uchi")))
			if partner_in_cabin_main:
				# R6-01: only emerge an autonomous partner on daytime main-room duty; when the partner
				# is controlled by the player or an Agent, another resident's walk request MUST only
				# compute the cabin porch approach cell and NEVER change the partner's location!
				var porch_c: Vector2i = k.autonomy.resolve_cabin_porch_cell(k.villagers, tm, nav, "starter_uchi")
				if porch_c.x >= 0:
					target_pos = porch_c
					need_emerge = partner_autonomous
	if target_pos.x < 0 or not bool(tm.call("in_bounds", target_pos.x, target_pos.y)):
		return {"ok": false, "reason": "manager_not_nearby" if target_cid == "starter_uchi" else "resident_not_nearby"}
	var target_h: int = int(tm.call("get_height", target_pos.x, target_pos.y))
	var space: PhysicsDirectSpaceState3D = null
	if not stay_behind and k.player_actor != null and k.player_actor.is_inside_tree() and k.player_actor.get_world_3d() != null:
		space = k.player_actor.get_world_3d().direct_space_state
	var cands: Array = []
	for dz in range(-2, 3):
		for dx in range(-2, 3):
			if dx == 0 and dz == 0:
				continue
			if float(dx * dx + dz * dz) > 5.29: # 2.3^2
				continue
			var cand := target_pos + Vector2i(dx, dz)
			if not bool(tm.call("in_bounds", cand.x, cand.y)) or not bool(nav.call("is_walkable", cand.x, cand.y)):
				continue
			if int(tm.call("get_height", cand.x, cand.y)) != target_h:
				continue
			if space != null and not ValleyPhysicsContract._is_capsule_free_at(space, tm.call("cell_center_world", cand.x, cand.y), 0.42, 1.76):
				continue
			var ring := maxi(absi(dx), absi(dz))
			# Prefer E/W side-by-side cells so the -28.5° oblique camera avoids N/S body occlusion,
			# while keeping N/S penalty modest (2.5 tiles <= 5m) near walls/corridors.
			var ring_pen := 0.0
			if absi(dx) == 1 and dz == 0:
				ring_pen = 0.0
			elif ring == 1 and absi(dx) == 1:
				ring_pen = 1.2
			elif dx == 0 and absi(dz) == 1:
				ring_pen = 2.5
			else:
				ring_pen = 5.0 if absi(dx) >= 1 else 7.0
			cands.append({"cell": cand, "bias": ring_pen})
	var multi_res: Dictionary = nav.call("find_path_to_any_cell", here, cands) as Dictionary
	if bool(multi_res.get("ok", false)):
		if need_emerge:
			k.autonomy.emerge_partner_from_cabin("starter_uchi", k.world_props, 45.0)
		var out_res := {"ok": true, "cell": multi_res["goal_cell"] as Vector2i, "face": target_pos, "target_cid": target_cid}
		if partner_in_cabin_main and not need_emerge:
			out_res["manager_in_cabin"] = true
		return out_res
	return {"ok": false, "reason": "manager_not_nearby" if target_cid == "starter_uchi" else "resident_not_nearby"}


static func destination(k: Node, args: Dictionary, coords: Dictionary, cid: String = "clover") -> Dictionary:
	var key := String(cid).strip_edges().to_lower()
	if key.is_empty():
		key = "clover"
	var is_partner := key != "clover"
	var here: Vector2i = _resident_here_cell(k, key)
	var on_harbor := _is_traveler_on_harbor(k, key)
	var stay_behind := _is_stay_behind(k, key)
	var anav = _resident_nav(k, key)
	var name = args.get("destination", "")
	if not name is String or not args.get("pid", "") is String or not coords.ok:
		return {"ok": false, "reason": "invalid_params"}
	if int(not name.is_empty()) + int(args.has("pid")) + int(coords.mode == "explicit") != 1:
		return {"ok": false, "reason": "choose_one_destination"}
	if (is_partner or stay_behind) and not coords.mode == "explicit":
		## R2-T.3 / Phase 5B: never resolve a partner or stay-behind resident through hero_life.targets(k).
		if args.has("pid"):
			return _resident_pid_target(k, key, String(args.get("pid", "")), here)
		var nm := String(name)
		if nm in ["fishing_spot", "shore"]:
			return {"ok": false, "reason": "unsupported_partner_destination"}
		if nm == "manager":
			if key == "starter_uchi":
				return {"ok": false, "reason": "unsupported_partner_destination"}
			return _find_resident_approach_cell(k, key, "starter_uchi", here)
		var nm_low := nm.strip_edges().to_lower()
		if nm_low != key and k.has_method("is_playable_resident") and bool(k.call("is_playable_resident", nm_low)):
			return _find_resident_approach_cell(k, key, nm_low, here)
	if coords.mode == "explicit":
		var cell := Vector2i(coords.cx, coords.cz)
		if anav == null or not anav.is_walkable(cell.x, cell.y):
			return {"ok": false, "reason": "invalid_target_cell", "terrain": terrain(k, cell, key)}
		return {"ok": true, "cell": cell}
	if on_harbor:
		var eff_name := "plaza" if String(name) == "outdoors" else String(name)
		var h_doors := landmarks(k, key)
		if h_doors.has(eff_name):
			return {"ok": true, "cell": Vector2i(h_doors[eff_name][0], h_doors[eff_name][1])}
		return {"ok": false, "reason": "unknown_destination"}
	if stay_behind:
		var sb_doors := landmarks(k, key)
		if sb_doors.has(String(name)):
			return {"ok": true, "cell": Vector2i(sb_doors[String(name)][0], sb_doors[String(name)][1])}
		return {"ok": false, "reason": "unknown_destination"}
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
		return _find_resident_approach_cell(k, key, "starter_uchi", here)
	var dest_cid_low := String(name).strip_edges().to_lower()
	if dest_cid_low != key and k.has_method("is_playable_resident") and bool(k.call("is_playable_resident", dest_cid_low)):
		return _find_resident_approach_cell(k, key, dest_cid_low, here)
	if name in ["shop", "partner_cabin"] and bool(k.villagers.get("cabin_pending")):
		return {"ok": false, "reason": "cabin_pending"}
	var doors := landmarks(k, key)
	if doors.has(name):
		return {"ok": true, "cell": Vector2i(doors[name][0], doors[name][1])}
	return {"ok": false, "reason": "unknown_destination"}


static func _collect_other_outdoor_resident_cells(k: Node, walker_cid: String) -> Array[Vector2i]:
	## Collects current & active-walk target cells of all OTHER outdoor residents on the same map
	## so concurrent multi-Agent navigation never stacks two bodies onto the same tile.
	var cells: Array[Vector2i] = []
	var key := walker_cid.strip_edges().to_lower()
	var stay_behind := _is_stay_behind(k, key)
	var all_cids: Array[String] = []
	if k.has_method("list_resident_ids"):
		for rv in (k.call("list_resident_ids") as Array):
			all_cids.append(String(rv).strip_edges().to_lower())
	else:
		all_cids = ["clover", "starter_uchi"]
	var pc_ctrl: Variant = k.get("player_controller")
	for ocid in all_cids:
		if ocid.is_empty() or ocid == key:
			continue
		if _is_stay_behind(k, ocid) != stay_behind:
			continue
		if k.has_method("_is_resident_indoors") and bool(k.call("_is_resident_indoors", ocid)):
			continue
		var act_o: Variant = null
		if stay_behind:
			if k.has_method("get_stay_behind_actor"):
				act_o = k.call("get_stay_behind_actor", ocid)
		elif ocid == "clover":
			act_o = k.get("player_actor")
		elif k.get("world_props") != null and k.world_props.has_method("get_npc_actor"):
			act_o = k.world_props.get_npc_actor(ocid)
		if is_instance_valid(act_o) and act_o is Node3D and (stay_behind or bool((act_o as Node3D).is_visible_in_tree())):
			var ap: Vector3 = act_o.get("current_anchor_pos") as Vector3 if act_o.get("current_anchor_pos") is Vector3 else (act_o as Node3D).position
			var ac := Map.world_to_cell(ap.x, ap.z)
			if not cells.has(ac):
				cells.append(ac)
		if pc_ctrl != null and pc_ctrl.has_method("get_mover"):
			var mv_o: Variant = pc_ctrl.call("get_mover", ocid)
			if mv_o != null and mv_o.has_method("is_moving") and bool(mv_o.call("is_moving")):
				var wps_v: Variant = mv_o.get("_nav_waypoints")
				if wps_v is Array and not (wps_v as Array).is_empty():
					var last_wp: Vector3 = (wps_v as Array)[(wps_v as Array).size() - 1] as Vector3
					var gc := Map.world_to_cell(last_wp.x, last_wp.z)
					if not cells.has(gc):
						cells.append(gc)
	return cells


static func resolve_unstacked_walk_cell(k: Node, walker_cid: String, raw_cell: Vector2i, here: Vector2i) -> Vector2i:
	## If `raw_cell` is already occupied or claimed as a walk destination by another outdoor resident,
	## pick the closest reachable unoccupied walkable cell at the same elevation (preferring E/W offset
	## |dx| >= 1, dz == 0 for |Δx| >= 1.15m anti-stacking readability).
	var tm = _resident_map(k, walker_cid)
	var nav = _resident_nav(k, walker_cid)
	if tm == null or nav == null or not bool(tm.call("in_bounds", raw_cell.x, raw_cell.y)):
		return raw_cell
	var occupied := _collect_other_outdoor_resident_cells(k, walker_cid)
	if occupied.is_empty():
		return raw_cell
	var conflicts := false
	for oc in occupied:
		if oc == raw_cell:
			conflicts = true
			break
	if not conflicts:
		return raw_cell
	var base_h: int = int(tm.call("get_height", raw_cell.x, raw_cell.y))
	var cands: Array = []
	for dz in range(-2, 3):
		for dx in range(-2, 3):
			if dx == 0 and dz == 0:
				continue
			var cand := raw_cell + Vector2i(dx, dz)
			if not bool(tm.call("in_bounds", cand.x, cand.y)) or not bool(nav.call("is_walkable", cand.x, cand.y)):
				continue
			if int(tm.call("get_height", cand.x, cand.y)) != base_h:
				continue
			var blocked_by_peer := false
			for oc in occupied:
				if oc == cand:
					blocked_by_peer = true
					break
			if blocked_by_peer:
				continue
			var ring := maxi(absi(dx), absi(dz))
			var pen := 0.0
			if absi(dx) == 1 and dz == 0:
				pen = 0.0
			elif ring == 1 and absi(dx) == 1:
				pen = 4.5
			elif dx == 0 and absi(dz) == 1:
				pen = 6.0
			elif absi(dx) == 2 and dz == 0:
				pen = 7.5
			else:
				pen = 9.0 + float(ring)
			cands.append({"cell": cand, "bias": pen})
	if cands.is_empty():
		return raw_cell
	var res: Dictionary = nav.call("find_path_to_any_cell", here, cands) as Dictionary
	if bool(res.get("ok", false)) and res.get("goal_cell") is Vector2i:
		return res["goal_cell"] as Vector2i
	return raw_cell
