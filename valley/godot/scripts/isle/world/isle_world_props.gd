extends Node3D
class_name IsleWorldProps
## Procedural HD-2D 3D renderer for MaiValley ACNH landmarks, active-acre trees/rocks/weeds/items,
## tents, airport seaplane, plaza campfire, tent placement ghost, and original MaiValley NPCs.

const IsleTileMapScript = preload("res://scripts/isle/world/isle_tile_map.gd")
const IsleContentDBScript = preload("res://scripts/isle/core/isle_content_db.gd")
const IsleOnboardingScript = preload("res://scripts/isle/facilities/isle_onboarding.gd")
const IsleItemModelForgeScript = preload("res://scripts/isle/world/isle_item_model_forge.gd")

var tile_map: IsleTileMapScript
var catalog: ValleyCatalog
var db: IsleContentDBScript

var _landmarks_root: Node3D
var _props_root: Node3D
var _npcs_root: Node3D
var _ghost_node: Node3D
var _seaplane_node: Node3D
var _campfire_flame: Node3D
var _campfire_light: OmniLight3D

var _prop_nodes: Dictionary = {} # placement_id -> Node3D
var _npc_actors: Dictionary = {} # npc_id -> ValleyResidentActor
var _shake_anims: Dictionary = {} # placement_id -> float remaining_sec
var _mat_palette: ShaderMaterial
var _time_acc: float = 0.0
var _last_center_acre: Vector2i = Vector2i(-99, -99)


func setup(p_tile_map: IsleTileMapScript, p_catalog: ValleyCatalog, p_db: IsleContentDBScript) -> void:
	tile_map = p_tile_map
	catalog = p_catalog
	db = p_db
	if catalog != null:
		_mat_palette = catalog.get_surface_material("palette", "warm", {}, false)
	_landmarks_root = Node3D.new()
	_landmarks_root.name = "IsleLandmarks"
	add_child(_landmarks_root)
	_props_root = Node3D.new()
	_props_root.name = "IsleDynamicProps"
	add_child(_props_root)
	_npcs_root = Node3D.new()
	_npcs_root.name = "IsleNpcs"
	add_child(_npcs_root)


func rebuild_landmarks(onboarding: IsleOnboardingScript) -> void:
	for ch in _landmarks_root.get_children():
		ch.free()
	_seaplane_node = null
	_campfire_flame = null
	_campfire_light = null
	if tile_map == null:
		return
	_build_resident_services_tent(onboarding)
	_build_airport_dock_and_seaplane()


func _build_resident_services_tent(onboarding: IsleOnboardingScript) -> void:
	var po := tile_map.get_plaza_origin()
	var center_x := (float(po.x) + 3.0) * IsleTileMapScript.TILE_SIZE_M + IsleTileMapScript.ORIGIN_X
	var north_z := (float(po.y) + 1.0) * IsleTileMapScript.TILE_SIZE_M + IsleTileMapScript.ORIGIN_Z
	var base_y := tile_map.world_surface_y(center_x, north_z)

	var root := Node3D.new()
	root.name = "ResidentServicesTent"
	root.position = Vector3(center_x, base_y, north_z)
	_landmarks_root.add_child(root)

	# Spacious canvas canopy tent (4.4m wide x 3.2m deep)
	_add_tent_mesh(root, Vector3(0.0, 0.0, 0.0), Vector2(4.4, 3.1), 2.55, Color(0.95, 0.91, 0.82), Color(0.54, 0.76, 0.60), Color(0.72, 0.52, 0.34))

	# Outdoor DIY workbench tree stump on right side of tent
	var stump := _make_box_mesh(Vector3(0.75, 0.62, 0.75), Color(0.62, 0.43, 0.28))
	stump.position = Vector3(2.85, 0.31, 0.45)
	root.add_child(stump)
	var stump_top := _make_box_mesh(Vector3(0.68, 0.08, 0.68), Color(0.84, 0.71, 0.50))
	stump_top.position = Vector3(2.85, 0.64, 0.45)
	root.add_child(stump_top)

	# Wooden island bulletin board on left edge of plaza
	var post_l := _make_box_mesh(Vector3(0.14, 1.35, 0.14), Color(0.56, 0.39, 0.25))
	post_l.position = Vector3(-3.35, 0.675, 0.65)
	root.add_child(post_l)
	var post_r := _make_box_mesh(Vector3(0.14, 1.35, 0.14), Color(0.56, 0.39, 0.25))
	post_r.position = Vector3(-2.35, 0.675, 0.65)
	root.add_child(post_r)
	var board := _make_box_mesh(Vector3(1.18, 0.76, 0.10), Color(0.86, 0.76, 0.60))
	board.position = Vector3(-2.85, 1.15, 0.65)
	root.add_child(board)

	# Warm Plaza Campfire south of the tent (lit during onboarding/evening!)
	var fire_root := Node3D.new()
	fire_root.name = "PlazaCampfire"
	fire_root.position = Vector3(0.0, 0.0, 3.6)
	root.add_child(fire_root)
	for i in range(6):
		var ang := float(i) * TAU / 6.0
		var stone := _make_box_mesh(Vector3(0.28, 0.20, 0.24), Color(0.58, 0.56, 0.54))
		stone.position = Vector3(cos(ang) * 0.56, 0.10, sin(ang) * 0.56)
		stone.rotation.y = ang
		fire_root.add_child(stone)
	var log_a := _make_box_mesh(Vector3(0.78, 0.16, 0.16), Color(0.49, 0.32, 0.20))
	log_a.position = Vector3(0.0, 0.14, 0.0)
	log_a.rotation.y = 0.55
	fire_root.add_child(log_a)
	var log_b := _make_box_mesh(Vector3(0.78, 0.16, 0.16), Color(0.45, 0.29, 0.18))
	log_b.position = Vector3(0.0, 0.16, 0.0)
	log_b.rotation.y = -0.65
	fire_root.add_child(log_b)

	var lit := (onboarding == null or onboarding.phase in [IsleOnboardingScript.PHASE_NAMING_CEREMONY, IsleOnboardingScript.PHASE_DAY1_SLEEP, IsleOnboardingScript.PHASE_ACTIVE])
	_campfire_flame = Node3D.new()
	_campfire_flame.visible = lit
	fire_root.add_child(_campfire_flame)
	var fl_outer := _make_box_mesh(Vector3(0.36, 0.52, 0.36), Color(0.95, 0.52, 0.24), true)
	fl_outer.position = Vector3(0.0, 0.42, 0.0)
	_campfire_flame.add_child(fl_outer)
	var fl_inner := _make_box_mesh(Vector3(0.22, 0.38, 0.22), Color(0.98, 0.84, 0.42), true)
	fl_inner.position = Vector3(0.0, 0.46, 0.0)
	_campfire_flame.add_child(fl_inner)

	_campfire_light = OmniLight3D.new()
	_campfire_light.position = Vector3(0.0, 1.0, 0.0)
	_campfire_light.light_color = Color(1.0, 0.72, 0.40)
	_campfire_light.light_energy = 1.4 if lit else 0.0
	_campfire_light.omni_range = 7.5
	fire_root.add_child(_campfire_light)


func _build_airport_dock_and_seaplane() -> void:
	var at := tile_map.get_airport_tile()
	var wp := tile_map.cell_center_world(at.x, at.y)
	var root := Node3D.new()
	root.name = "AirportSeaplaneDock"
	root.position = Vector3(wp.x, wp.y, wp.z)
	_landmarks_root.add_child(root)

	# Teal & warm-cream Airport Welcome Gatehouse right at the northern end of the dock
	var body := _make_box_mesh(Vector3(4.6, 2.2, 2.6), Color(0.94, 0.90, 0.82))
	body.position = Vector3(0.0, 1.1, -3.2)
	root.add_child(body)
	var roof := _make_box_mesh(Vector3(5.0, 0.45, 3.0), Color(0.33, 0.56, 0.72))
	roof.position = Vector3(0.0, 2.38, -3.2)
	root.add_child(roof)
	var door := _make_box_mesh(Vector3(1.1, 1.5, 0.12), Color(0.42, 0.65, 0.74))
	door.position = Vector3(0.0, 0.75, -1.88)
	root.add_child(door)

	# Floating procedural pixel seaplane docked beside the pier!
	var plane := Node3D.new()
	plane.name = "MaiSeaplane"
	plane.position = Vector3(3.4, -0.15, 2.4)
	plane.rotation.y = -0.35
	root.add_child(plane)
	_seaplane_node = plane
	var fuse := _make_box_mesh(Vector3(1.3, 1.1, 3.4), Color(0.35, 0.64, 0.76))
	fuse.position = Vector3(0.0, 0.85, 0.0)
	plane.add_child(fuse)
	var stripe := _make_box_mesh(Vector3(1.36, 0.24, 3.44), Color(0.94, 0.89, 0.78))
	stripe.position = Vector3(0.0, 0.78, 0.0)
	plane.add_child(stripe)
	var wing := _make_box_mesh(Vector3(4.4, 0.18, 1.2), Color(0.94, 0.56, 0.38))
	wing.position = Vector3(0.0, 1.48, -0.1)
	plane.add_child(wing)
	var tail := _make_box_mesh(Vector3(0.22, 0.95, 0.75), Color(0.94, 0.56, 0.38))
	tail.position = Vector3(0.0, 1.52, -1.45)
	plane.add_child(tail)
	for sx in [-0.85, 0.85]:
		var flt := _make_box_mesh(Vector3(0.36, 0.28, 2.8), Color(0.92, 0.88, 0.80))
		flt.position = Vector3(sx, 0.14, 0.1)
		plane.add_child(flt)


func sync_npcs(onboarding: IsleOnboardingScript) -> void:
	if tile_map == null or db == null:
		return
	var po := tile_map.get_plaza_origin()
	var layout_spots := {
		"steward_mai": Vector2i(po.x + 3, po.y + 3),
		"twin_lizi": Vector2i(po.x + 1, po.y + 3),
		"twin_songguo": Vector2i(po.x + 5, po.y + 3),
		"starter_uchi": Vector2i(po.x + 0, po.y + 5),
		"starter_jock": Vector2i(po.x + 6, po.y + 5),
	}
	if onboarding != null and onboarding.phase != IsleOnboardingScript.PHASE_LANDED_DOCK:
		for sid in ["starter_uchi", "starter_jock"]:
			if onboarding.villager_tent_cells.has(sid):
				var tc: Vector2i = onboarding.villager_tent_cells[sid] as Vector2i
				layout_spots[sid] = Vector2i(tc.x + 1, tc.y + 4)

	# Give each plaza NPC a visually distinct outfit & palette tint so no two look identical!
	var preset_map := {
		"steward_mai": "marina",
		"twin_lizi": "asya",
		"twin_songguo": "whale",
		"starter_uchi": "clover",
		"starter_jock": "marina",
	}
	var tint_map := {
		"steward_mai": Color(1.0, 0.92, 0.78),
		"twin_lizi": Color(1.0, 0.90, 0.80),
		"twin_songguo": Color(0.88, 0.96, 1.0),
		"starter_uchi": Color(1.0, 0.86, 0.92),
		"starter_jock": Color(0.84, 0.98, 0.86),
	}
	var reg: ValleyCharacterRegistry = ValleyCharacterRegistry.get_shared(catalog)

	for nid in layout_spots.keys():
		var cell: Vector2i = layout_spots[nid] as Vector2i
		var wp := tile_map.cell_center_world(cell.x, cell.y)
		if _npc_actors.has(nid) and is_instance_valid(_npc_actors[nid]):
			var existing: ValleyResidentActor = _npc_actors[nid] as ValleyResidentActor
			existing.current_anchor_pos = wp
			existing.position = wp
			continue
		var actor := ValleyResidentActor.new()
		actor.name = "Npc_%s" % nid
		_npcs_root.add_child(actor)
		var preset := String(preset_map.get(nid, "marina"))
		var disp := db.get_npc_name(nid)
		var rec: Dictionary = reg.get_character_record(preset, true) if reg != null else {}
		if not rec.is_empty():
			var nrec := rec.duplicate(true)
			nrec["id"] = String(nid)
			nrec["name"] = disp
			actor.setup_resident_from_record(nrec, wp, {}, -31.0, 0.0, false)
		else:
			actor.setup_resident("res://assets/characters/%s_front.png" % preset, wp, {}, -31.0, 0.0, reg)
		if actor.sprite_mat != null and tint_map.has(nid):
			actor.sprite_mat.set_shader_parameter("albedo_tint", tint_map[nid] as Color)
		_npc_actors[nid] = actor


func get_nearest_npc(world_pos: Vector3, max_dist_m: float = 3.2) -> Dictionary:
	var best_id := ""
	var best_d := max_dist_m
	var best_pos := Vector3.ZERO
	for nid in _npc_actors.keys():
		var a: ValleyResidentActor = _npc_actors[nid] as ValleyResidentActor
		if a == null or not is_instance_valid(a):
			continue
		var d := Vector2(a.current_anchor_pos.x - world_pos.x, a.current_anchor_pos.z - world_pos.z).length()
		if d < best_d:
			best_d = d
			best_id = String(nid)
			best_pos = a.current_anchor_pos
	if best_id.is_empty():
		return {}
	return {"npc_id": best_id, "name": db.get_npc_name(best_id) if db != null else best_id, "dist": best_d, "pos": best_pos}


func clear_dynamic_props() -> void:
	for pid_k in _prop_nodes.keys():
		var n: Node3D = _prop_nodes[pid_k] as Node3D
		if n != null and is_instance_valid(n):
			n.queue_free()
	_prop_nodes.clear()
	_shake_anims.clear()
	_last_center_acre = Vector2i(-99, -99)


func sync_active_props(center_acre: Vector2i, radius: int = 1, force: bool = false) -> void:
	if tile_map == null:
		return
	if not force and center_acre == _last_center_acre:
		return
	_last_center_acre = center_acre
	var min_x := maxi(0, (center_acre.x - radius) * IsleTileMapScript.ACRE_SIZE)
	var max_x := mini(IsleTileMapScript.WIDTH - 1, (center_acre.x + radius + 1) * IsleTileMapScript.ACRE_SIZE - 1)
	var min_z := maxi(0, (center_acre.y - radius) * IsleTileMapScript.ACRE_SIZE)
	var max_z := mini(IsleTileMapScript.HEIGHT - 1, (center_acre.y + radius + 1) * IsleTileMapScript.ACRE_SIZE - 1)

	var wanted: Dictionary = {}
	for pid_k in tile_map.placements.keys():
		var p: Dictionary = tile_map.placements[pid_k] as Dictionary
		var cx := int(p.get("cx", 0))
		var cz := int(p.get("cz", 0))
		if cx < min_x or cx > max_x or cz < min_z or cz > max_z:
			continue
		var pid := String(pid_k)
		wanted[pid] = true
		if not _prop_nodes.has(pid) or not is_instance_valid(_prop_nodes[pid]):
			var node := _spawn_prop_node(p)
			if node != null:
				_props_root.add_child(node)
				_prop_nodes[pid] = node
		else:
			# Update fruit visibility if tree fruit count changed
			var pk_s := String(p.get("kind", ""))
			if pk_s == "fruit_tree" or (pk_s == "tree" and String(p.get("subtype", "")) == "fruit"):
				var tn: Node3D = _prop_nodes[pid] as Node3D
				var fc_node := tn.get_node_or_null("FruitCluster")
				if fc_node != null:
					fc_node.visible = int(p.get("fruit_count", 3)) > 0

	var to_remove: Array = []
	for pid_old in _prop_nodes.keys():
		if not wanted.has(pid_old):
			to_remove.append(pid_old)
	for pid_old in to_remove:
		var n: Node3D = _prop_nodes[pid_old] as Node3D
		if n != null and is_instance_valid(n):
			n.queue_free()
		_prop_nodes.erase(pid_old)


func play_tree_shake(pid: String) -> void:
	_shake_anims[pid] = 0.42


func show_tent_ghost(cell: Vector2i, is_valid: bool) -> void:
	if tile_map == null:
		return
	if _ghost_node == null or not is_instance_valid(_ghost_node):
		_ghost_node = Node3D.new()
		_ghost_node.name = "TentGhost"
		add_child(_ghost_node)
		var footprint := _make_box_mesh(Vector3(5.6, 0.08, 5.6), Color(0.58, 0.84, 0.64, 0.55), true)
		footprint.name = "Footprint"
		footprint.position = Vector3(0.0, 0.06, 0.0)
		_ghost_node.add_child(footprint)
		var body := _make_box_mesh(Vector3(3.8, 2.2, 3.2), Color(0.95, 0.90, 0.72, 0.55), true)
		body.name = "Body"
		body.position = Vector3(0.0, 1.1, 0.0)
		_ghost_node.add_child(body)
	_ghost_node.visible = true
	var cx_w := IsleTileMapScript.ORIGIN_X + (float(cell.x) + 1.5) * IsleTileMapScript.TILE_SIZE_M
	var cz_w := IsleTileMapScript.ORIGIN_Z + (float(cell.y) + 1.5) * IsleTileMapScript.TILE_SIZE_M
	var y_w := tile_map.world_surface_y(cx_w, cz_w)
	_ghost_node.position = Vector3(cx_w, y_w, cz_w)
	var fp := _ghost_node.get_node_or_null("Footprint") as MeshInstance3D
	if fp != null and fp.material_override is StandardMaterial3D:
		(fp.material_override as StandardMaterial3D).albedo_color = Color(0.58, 0.84, 0.64, 0.65) if is_valid else Color(0.90, 0.46, 0.38, 0.65)


func hide_tent_ghost() -> void:
	if _ghost_node != null and is_instance_valid(_ghost_node):
		_ghost_node.visible = false


func _process(delta: float) -> void:
	_time_acc += delta
	if _seaplane_node != null and is_instance_valid(_seaplane_node):
		_seaplane_node.position.y = -0.16 + sin(_time_acc * 1.9) * 0.055
		_seaplane_node.rotation.z = sin(_time_acc * 1.3) * 0.025
	if _campfire_flame != null and is_instance_valid(_campfire_flame) and _campfire_flame.visible:
		var s := 0.92 + sin(_time_acc * 9.5) * 0.12
		_campfire_flame.scale = Vector3(1.0, s, 1.0)
		if _campfire_light != null:
			_campfire_light.light_energy = 1.35 + sin(_time_acc * 7.2) * 0.18
	if not _shake_anims.is_empty():
		var done: Array = []
		for pid in _shake_anims.keys():
			var rem := float(_shake_anims[pid]) - delta
			if rem <= 0.0:
				done.append(pid)
				if _prop_nodes.has(pid) and is_instance_valid(_prop_nodes[pid]):
					(_prop_nodes[pid] as Node3D).rotation.z = 0.0
			else:
				_shake_anims[pid] = rem
				if _prop_nodes.has(pid) and is_instance_valid(_prop_nodes[pid]):
					(_prop_nodes[pid] as Node3D).rotation.z = sin(rem * 42.0) * 0.12 * (rem / 0.42)
		for d_pid in done:
			_shake_anims.erase(d_pid)


func _spawn_prop_node(p: Dictionary) -> Node3D:
	var kind := String(p.get("kind", ""))
	var cx := int(p.get("cx", 0))
	var cz := int(p.get("cz", 0))
	var w := maxi(1, int(p.get("w", 1)))
	var h := maxi(1, int(p.get("h", 1)))
	var wx := IsleTileMapScript.ORIGIN_X + (float(cx) + float(w) * 0.5) * IsleTileMapScript.TILE_SIZE_M
	var wz := IsleTileMapScript.ORIGIN_Z + (float(cz) + float(h) * 0.5) * IsleTileMapScript.TILE_SIZE_M
	var wy := tile_map.world_surface_y(wx, wz)

	var root := Node3D.new()
	root.position = Vector3(wx, wy, wz)

	if kind == "player_tent" or kind == "villager_tent":
		var roof_c := Color(0.95, 0.85, 0.48) if kind == "player_tent" else (Color(0.92, 0.66, 0.54) if String(p.get("npc_id", "")) == "starter_uchi" else Color(0.62, 0.82, 0.64))
		_add_tent_mesh(root, Vector3.ZERO, Vector2(3.8, 3.2), 2.35, Color(0.96, 0.92, 0.84), roof_c, Color(0.68, 0.48, 0.30))
		return root

	if kind == "tree" or kind == "fruit_tree" or kind == "hardwood_tree" or kind == "cedar_tree":
		var is_f := (kind == "fruit_tree") or (String(p.get("subtype", "")) == "fruit")
		var is_c := (kind == "cedar_tree") or (String(p.get("subtype", "")) == "cedar")
		var bid := "tree_apple_lowpoly" if is_f else ("tree_pine_lowpoly" if is_c else "tree_oak_lowpoly")
		var inst := _instantiate_catalog_block(bid)
		if inst != null:
			root.add_child(inst)
		if is_f:
			var fc := Node3D.new()
			fc.name = "FruitCluster"
			fc.visible = int(p.get("fruit_count", 3)) > 0
			var fcol := Color.html(String(db.get_item(String(p.get("fruit_id", "fruit_apple"))).get("color", "#D4645C"))) if db != null else Color(0.84, 0.39, 0.36)
			for off in [Vector3(-0.48, 2.25, 0.42), Vector3(0.45, 2.40, 0.36), Vector3(0.02, 2.72, 0.52)]:
				var fr := _make_box_mesh(Vector3(0.28, 0.28, 0.28), fcol)
				fr.position = off
				fc.add_child(fr)
			root.add_child(fc)
		return root

	if kind == "rock":
		var inst := _instantiate_catalog_block("env_mossy_boulders")
		if inst != null:
			root.add_child(inst)
		return root

	if kind == "flower":
		var inst := _instantiate_catalog_block("env_wildflower_patch")
		if inst != null:
			root.add_child(inst)
		return root

	if kind == "weed":
		for off in [Vector3(-0.22, 0.14, 0.10), Vector3(0.18, 0.18, -0.08), Vector3(0.0, 0.15, 0.16)]:
			var tuft := _make_box_mesh(Vector3(0.20, 0.30, 0.14), Color(0.42, 0.62, 0.32))
			tuft.position = off
			tuft.rotation.y = off.x * 2.5
			root.add_child(tuft)
		return root

	if kind == "ground_item" or kind == "shell":
		var iid := String(p.get("item_id", ""))
		var model := IsleItemModelForgeScript.build_item_model(iid, db, catalog)
		model.scale = Vector3.ONE * (0.95 if kind == "shell" else 0.85)
		root.add_child(model)
		return root

	if kind == "furniture":
		var iid := String(p.get("item_id", ""))
		var model := IsleItemModelForgeScript.build_item_model(iid, db, catalog)
		root.add_child(model)
		return root

	return root


func _instantiate_catalog_block(bid: String) -> Node3D:
	if catalog == null or bid.is_empty():
		return null
	var blk := catalog.get_block(bid)
	if blk.is_empty():
		return null
	var inst: Node3D = null
	if catalog.is_ugc_procedural(bid):
		var ugc_pkg: Dictionary = UgcProceduralAssetBuilder.instantiate_ugc_node(catalog, blk, int(blk.get("default_seed", 101)), {}, {}, false)
		inst = ugc_pkg.get("node", null) as Node3D
	elif catalog.is_palette_mesh(bid):
		var packed_p := catalog.get_cached_glb_scene(bid)
		if packed_p != null:
			inst = packed_p.instantiate() as Node3D
	else:
		var packed := catalog.get_cached_glb_scene(bid)
		if packed != null:
			inst = packed.instantiate() as Node3D
	if inst != null and not catalog.is_ugc_procedural(bid):
		ValleySceneLoader.bind_block_materials_with_catalog(catalog, inst, "clear", {}, false, false)
	return inst


func _add_tent_mesh(parent: Node3D, offset: Vector3, footprint: Vector2, height: float, canvas_col: Color, trim_col: Color, pole_col: Color) -> void:
	var hw := footprint.x * 0.5
	var hd := footprint.y * 0.5
	var skirt_h := height * 0.24
	# Ground woven rush mat
	var mat := _make_box_mesh(Vector3(footprint.x + 0.36, 0.08, footprint.y + 0.36), Color(0.82, 0.74, 0.54))
	mat.position = offset + Vector3(0.0, 0.04, 0.0)
	parent.add_child(mat)
	# Crisp triangular A-frame pitched tent prism (strictly CW front-facing!)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var add_tri := func(a: Vector3, b: Vector3, c: Vector3, n: Vector3) -> void:
		st.set_normal(n)
		st.add_vertex(a); st.add_vertex(b); st.add_vertex(c)
	var add_quad := func(a: Vector3, b: Vector3, c: Vector3, d: Vector3, n: Vector3) -> void:
		add_tri.call(a, b, c, n)
		add_tri.call(a, c, d, n)
	var p_blf := Vector3(-hw, 0.06, hd); var p_brf := Vector3(hw, 0.06, hd)
	var p_blb := Vector3(-hw, 0.06, -hd); var p_brb := Vector3(hw, 0.06, -hd)
	var p_slf := Vector3(-hw, skirt_h, hd); var p_srf := Vector3(hw, skirt_h, hd)
	var p_slb := Vector3(-hw, skirt_h, -hd); var p_srb := Vector3(hw, skirt_h, -hd)
	var p_rf := Vector3(0.0, height, hd + 0.14); var p_rb := Vector3(0.0, height, -hd - 0.14)
	# Side vertical canvas skirts
	add_quad.call(p_slb, p_slf, p_blf, p_blb, Vector3(-1, 0, 0))
	add_quad.call(p_srf, p_srb, p_brb, p_brf, Vector3(1, 0, 0))
	# Front & back gable walls (canvas)
	add_quad.call(p_slf, p_srf, p_brf, p_blf, Vector3(0, 0, 1))
	add_tri.call(Vector3(0.0, height, hd), p_srf, p_slf, Vector3(0, 0, 1))
	add_quad.call(p_srb, p_slb, p_blb, p_brb, Vector3(0, 0, -1))
	add_tri.call(Vector3(0.0, height, -hd), p_slb, p_srb, Vector3(0, 0, -1))
	var body_mi := MeshInstance3D.new()
	body_mi.mesh = st.commit()
	var body_m := StandardMaterial3D.new()
	body_m.albedo_color = Color(maxf(canvas_col.r, 0.16), maxf(canvas_col.g, 0.12), maxf(canvas_col.b, 0.12))
	body_m.roughness = 0.90
	body_mi.material_override = body_m
	body_mi.position = offset
	parent.add_child(body_mi)

	# Colored overhanging pitched canvas roof fly (distinct warm trim color!)
	var st_r := SurfaceTool.new()
	st_r.begin(Mesh.PRIMITIVE_TRIANGLES)
	var ov := 0.18
	var r_lf := Vector3(-hw - ov, skirt_h - 0.06, hd + ov)
	var r_lb := Vector3(-hw - ov, skirt_h - 0.06, -hd - ov)
	var r_rf := Vector3(hw + ov, skirt_h - 0.06, hd + ov)
	var r_rb := Vector3(hw + ov, skirt_h - 0.06, -hd - ov)
	var r_tf := Vector3(0.0, height + 0.06, hd + ov)
	var r_tb := Vector3(0.0, height + 0.06, -hd - ov)
	var n_l := Vector3(-(height - skirt_h), hw, 0.0).normalized()
	var n_r := Vector3(height - skirt_h, hw, 0.0).normalized()
	# Left roof slope (CW looking from -X/+Y)
	st_r.set_normal(n_l)
	st_r.add_vertex(r_tb); st_r.add_vertex(r_tf); st_r.add_vertex(r_lf)
	st_r.add_vertex(r_tb); st_r.add_vertex(r_lf); st_r.add_vertex(r_lb)
	# Right roof slope (CW looking from +X/+Y)
	st_r.set_normal(n_r)
	st_r.add_vertex(r_tf); st_r.add_vertex(r_tb); st_r.add_vertex(r_rb)
	st_r.add_vertex(r_tf); st_r.add_vertex(r_rb); st_r.add_vertex(r_rf)
	var roof_mi := MeshInstance3D.new()
	roof_mi.mesh = st_r.commit()
	var roof_m := StandardMaterial3D.new()
	roof_m.albedo_color = Color(maxf(trim_col.r, 0.16), maxf(trim_col.g, 0.12), maxf(trim_col.b, 0.12))
	roof_m.roughness = 0.88
	roof_m.cull_mode = BaseMaterial3D.CULL_DISABLED
	roof_mi.material_override = roof_m
	roof_mi.position = offset
	parent.add_child(roof_mi)

	# Pine ridge pole + front crossed A-frame poles
	var ridge := _make_box_mesh(Vector3(0.18, 0.18, footprint.y + 0.56), pole_col)
	ridge.position = offset + Vector3(0.0, height + 0.08, 0.0)
	parent.add_child(ridge)
	# Warm cozy tent entrance flap + doorway shadow (never pure black!)
	var door := _make_box_mesh(Vector3(1.06, 1.24, 0.10), Color(0.28, 0.19, 0.18))
	door.position = offset + Vector3(0.0, 0.68, hd + 0.02)
	parent.add_child(door)
	# Tied-back warm entrance flaps flanking the doorway
	for sx in [-0.66, 0.66]:
		var flap := _make_box_mesh(Vector3(0.28, 1.18, 0.14), trim_col)
		flap.position = offset + Vector3(sx, 0.66, hd + 0.06)
		parent.add_child(flap)
	# Hanging warm glowing camp lantern + soft cozy pool light
	var lant := _make_box_mesh(Vector3(0.24, 0.30, 0.24), Color(1.0, 0.90, 0.58), true)
	lant.position = offset + Vector3(0.86, 1.16, hd + 0.26)
	parent.add_child(lant)
	var lamp_l := OmniLight3D.new()
	lamp_l.position = offset + Vector3(0.86, 1.25, hd + 0.45)
	lamp_l.light_color = Color(1.0, 0.80, 0.48)
	lamp_l.light_energy = 0.85
	lamp_l.omni_range = 4.2
	parent.add_child(lamp_l)


func _make_box_mesh(sz: Vector3, col: Color, emissive: bool = false) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = sz
	mi.mesh = bm
	var m := StandardMaterial3D.new()
	# Strictly floor RGB >= 35/25/24 (zero pure black!)
	var safe_c := Color(maxf(col.r, 0.14), maxf(col.g, 0.10), maxf(col.b, 0.10), col.a)
	m.albedo_color = safe_c
	m.roughness = 0.92
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED if emissive else BaseMaterial3D.SHADING_MODE_PER_PIXEL
	if col.a < 0.99:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mi.material_override = m
	return mi
