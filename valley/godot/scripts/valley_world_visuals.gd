extends Node3D
class_name ValleyWorldVisuals
## Mai Valley · 3D World Visuals for Live Playable Loops
## Renders visible 3D tree & fallen apples, swimming pond fish shadows, 3D fishing line & bobber,
## and multi-stage 3D garden bed soil moisture, sprouts, blooms, and ripe crops.

const UI = preload("res://scripts/valley_pocket_ui_theme.gd")

var game: Control = null
var scene_loader: ValleySceneLoader = null
var runtime = null

var _fruits_root: Node3D = null
var _fish_shadows_root: Node3D = null
var _garden_root: Node3D = null
var _bobbers_root: Node3D = null
var _cooking_fx_root: Node3D = null
var _cooking_rigs: Dictionary = {} # station_uid -> { "root": Node3D, "puffs": Array[MeshInstance3D], "t": float }

var _fish_swim_agents: Array[Dictionary] = []
var _tree_shakes: Dictionary = {} # uid -> { "node": Node3D, "t": float, "dur": float, "orig_rot_z": float }
var _bobber_rigs: Dictionary = {} # cast_id -> { "root": Node3D, "bobber": MeshInstance3D, "line": MeshInstance3D, "splash": Node3D }

var _mat_cache: Dictionary = {}
var _mat_water_shadow: StandardMaterial3D = null
var _mat_line: StandardMaterial3D = null
var _mat_wet_soil: StandardMaterial3D = null
var _mat_bobber_top: StandardMaterial3D = null
var _mat_bobber_bot: StandardMaterial3D = null
var _mat_splash: StandardMaterial3D = null


func setup(p_game: Control, p_loader: ValleySceneLoader, p_runtime) -> void:
	game = p_game
	scene_loader = p_loader
	runtime = p_runtime
	name = "ValleyWorldVisuals"

	_fruits_root = Node3D.new()
	_fruits_root.name = "WorldFruitsRoot"
	add_child(_fruits_root)

	_fish_shadows_root = Node3D.new()
	_fish_shadows_root.name = "WorldFishShadowsRoot"
	add_child(_fish_shadows_root)

	_garden_root = Node3D.new()
	_garden_root.name = "WorldGardenCropsRoot"
	add_child(_garden_root)

	_bobbers_root = Node3D.new()
	_bobbers_root.name = "WorldFishingBobbersRoot"
	add_child(_bobbers_root)

	_cooking_fx_root = Node3D.new()
	_cooking_fx_root.name = "WorldCookingFxRoot"
	add_child(_cooking_fx_root)

	_init_shared_materials()


func _init_shared_materials() -> void:
	_mat_water_shadow = StandardMaterial3D.new()
	_mat_water_shadow.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_mat_water_shadow.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_mat_water_shadow.albedo_color = Color(0.14, 0.25, 0.30, 0.72)

	_mat_line = StandardMaterial3D.new()
	_mat_line.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_mat_line.albedo_color = Color("#FAF8F0")

	_mat_wet_soil = StandardMaterial3D.new()
	_mat_wet_soil.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
	_mat_wet_soil.albedo_color = Color("#4E332B")
	_mat_wet_soil.roughness = 0.85

	_mat_bobber_top = StandardMaterial3D.new()
	_mat_bobber_top.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
	_mat_bobber_top.albedo_color = Color("#EE895C")
	_mat_bobber_top.roughness = 0.65
	_mat_bobber_top.emission_enabled = true
	_mat_bobber_top.emission = Color("#EE895C")
	_mat_bobber_top.emission_energy_multiplier = 0.42

	_mat_bobber_bot = StandardMaterial3D.new()
	_mat_bobber_bot.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
	_mat_bobber_bot.albedo_color = Color("#FAF4E6")
	_mat_bobber_bot.roughness = 0.65
	_mat_bobber_bot.emission_enabled = true
	_mat_bobber_bot.emission = Color("#FAF4E6")
	_mat_bobber_bot.emission_energy_multiplier = 0.42

	_mat_splash = StandardMaterial3D.new()
	_mat_splash.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
	_mat_splash.albedo_color = Color("#FAF8F0")
	_mat_splash.roughness = 0.65
	_mat_splash.emission_enabled = true
	_mat_splash.emission = Color("#FAF8F0")
	_mat_splash.emission_energy_multiplier = 0.50


func _get_palette_mat(ramp_name: String, step_idx: int = 1) -> StandardMaterial3D:
	var key: String = "%s:%d" % [ramp_name, step_idx]
	if _mat_cache.has(key):
		return _mat_cache[key] as StandardMaterial3D
	var col: Color = Color("#C95652")
	var cat: ValleyCatalog = scene_loader.catalog if scene_loader != null else null
	if cat != null and cat.ramp_base_colors.has(ramp_name):
		col = cat.ramp_base_colors[ramp_name]
		if step_idx == 0:
			col = col.lightened(0.14)
	else:
		match ramp_name:
			"roof_berry_red": col = Color("#C95652")
			"foliage_meadow": col = Color("#637C55")
			"wood_dark": col = Color("#694C42")
			"fabric_coral": col = Color("#EE895C")
			"wall_cream": col = Color("#FAF4E6")
			"wall_butter": col = Color("#F2DFAB")
			"roof_terracotta": col = Color("#C96B49")
			"roof_lavender": col = Color("#9B86BD")
			"wall_blush": col = Color("#E8998D")
			"wall_sky": col = Color("#8EC7D2")
			"fabric_ochre": col = Color("#D9A84E")
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
	mat.albedo_color = col
	mat.roughness = 0.72
	_mat_cache[key] = mat
	return mat


func _clear_children(n: Node3D) -> void:
	if n == null:
		return
	for ch in n.get_children():
		n.remove_child(ch)
		ch.queue_free()


func sync_all() -> void:
	_clear_bobbers()
	_clear_children(_cooking_fx_root)
	_cooking_rigs.clear()
	_sync_fruits()
	_sync_fish_shadows()
	_sync_garden_plants()


func sync_fruits() -> void:
	_sync_fruits()


func sync_garden_plants() -> void:
	_sync_garden_plants()


func _sync_fruits() -> void:
	_clear_children(_fruits_root)
	if scene_loader == null or runtime == null or runtime.foraging == null:
		return
	var sc_path: String = scene_loader.current_scene_path
	if sc_path.begins_with("guest://") or scene_loader.is_indoor_scene:
		return
	var fruits: Array[Dictionary] = runtime.foraging.list_fruits_in_scene(sc_path)
	var tree_slot_offsets: Array[Vector3] = [
		Vector3(-0.72, 2.35, 0.78),
		Vector3(0.68, 2.52, 0.74),
		Vector3(-0.18, 2.86, 0.96),
		Vector3(-0.82, 2.15, -0.35),
		Vector3(0.84, 2.24, -0.25),
		Vector3(0.12, 2.68, -0.68),
	]
	for f in fruits:
		var st: String = String(f.get("state", ""))
		if st == "harvested":
			continue
		var fuid: String = String(f.get("fruit_uid", ""))
		if st == "on_tree":
			var tid: String = String(f.get("tree_id", ""))
			var slot_i: int = int(f.get("fruit_slot", 0))
			var rec: Dictionary = scene_loader.find_record_by_uid(tid)
			if rec.is_empty() or not is_instance_valid(rec.get("node", null)):
				continue
			var tnode: Node3D = rec["node"] as Node3D
			var off: Vector3 = tree_slot_offsets[slot_i % tree_slot_offsets.size()]
			var apple_pos: Vector3 = tnode.global_position + off
			var apple_n: Node3D = _build_apple_mesh_node(0.24, false, fuid)
			apple_n.position = apple_pos
			_fruits_root.add_child(apple_n)
		elif st == "world_ground":
			var p_v: Variant = f.get("pos", Vector3.ZERO)
			var gp: Vector3 = p_v if p_v is Vector3 else Vector3.ZERO
			if p_v is Array and (p_v as Array).size() >= 3:
				var pa: Array = p_v as Array
				gp = Vector3(float(pa[0]), float(pa[1]), float(pa[2]))
			var gy: float = _sample_ground_y(gp.x, gp.z, gp.y)
			var ground_apple: Node3D = _build_apple_mesh_node(0.28, true, fuid)
			ground_apple.position = Vector3(gp.x, gy + 0.04, gp.z)
			_fruits_root.add_child(ground_apple)


func _build_apple_mesh_node(scale_m: float, pickable_ground: bool, fruit_uid: String) -> Node3D:
	var root := Node3D.new()
	root.name = "Fruit_" + fruit_uid

	var body := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(scale_m, scale_m * 0.92, scale_m)
	body.mesh = bm
	body.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	body.material_override = _get_palette_mat("roof_berry_red", 1)
	body.position = Vector3(0.0, scale_m * 0.46, 0.0)
	root.add_child(body)

	var stem := MeshInstance3D.new()
	var sm := BoxMesh.new()
	sm.size = Vector3(scale_m * 0.22, scale_m * 0.34, scale_m * 0.22)
	stem.mesh = sm
	stem.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	stem.material_override = _get_palette_mat("wood_dark", 1)
	stem.position = Vector3(0.0, scale_m * 1.0, 0.0)
	root.add_child(stem)

	var leaf := MeshInstance3D.new()
	var lm := BoxMesh.new()
	lm.size = Vector3(scale_m * 0.42, scale_m * 0.14, scale_m * 0.26)
	leaf.mesh = lm
	leaf.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	leaf.material_override = _get_palette_mat("foliage_meadow", 0)
	leaf.position = Vector3(scale_m * 0.22, scale_m * 0.98, 0.0)
	leaf.rotation_degrees = Vector3(0.0, 18.0, -16.0)
	root.add_child(leaf)

	if pickable_ground:
		var sb := StaticBody3D.new()
		sb.collision_layer = ValleyPhysicsContract.LAYER_INTERACTIVE_DEVICE
		sb.collision_mask = 0
		sb.set_meta("fallen_fruit_uid", fruit_uid)
		sb.set_meta("inst_uid", "fallen_fruit::" + fruit_uid)
		var cs := CollisionShape3D.new()
		var cbox := BoxShape3D.new()
		cbox.size = Vector3(scale_m * 2.1, scale_m * 1.9, scale_m * 2.1)
		cs.shape = cbox
		cs.position = Vector3(0.0, scale_m * 0.65, 0.0)
		sb.add_child(cs)
		root.add_child(sb)

	return root


func play_tree_shake_fx(tree_uid: String) -> void:
	if scene_loader == null or tree_uid.is_empty():
		return
	var rec: Dictionary = scene_loader.find_record_by_uid(tree_uid)
	if rec.is_empty() or not is_instance_valid(rec.get("node", null)):
		return
	var tnode: Node3D = rec["node"] as Node3D
	if scene_loader.has_method("checkout_node_from_batch"):
		scene_loader.checkout_node_from_batch(tnode)
	if not _tree_shakes.has(tree_uid):
		_tree_shakes[tree_uid] = {
			"node": tnode,
			"t": 0.0,
			"dur": 0.42,
			"orig_rot_z": tnode.rotation.z,
		}
	else:
		var rec_s: Dictionary = _tree_shakes[tree_uid]
		rec_s["t"] = 0.0
		_tree_shakes[tree_uid] = rec_s


func _sync_fish_shadows() -> void:
	_clear_children(_fish_shadows_root)
	_fish_swim_agents.clear()
	if scene_loader == null or game == null or scene_loader.is_indoor_scene or scene_loader.current_scene_path.begins_with("guest://"):
		return
	var tg = game.get("terrain_grid")
	if tg == null or not bool(tg.get("is_active")):
		return
	var cols: int = int(tg.get("cols"))
	var rows: int = int(tg.get("rows"))
	var cell_sz: float = maxf(0.5, float(tg.get("cell_size_m")))
	var water_cells: Array[Vector2i] = []
	for rz in range(1, rows - 1):
		for cx in range(1, cols - 1):
			if tg.is_water(cx, rz):
				water_cells.append(Vector2i(cx, rz))
	if water_cells.is_empty():
		return

	# Pick up to 4 well-spaced water cells across ponds/streams (prefer reachable shore-adjacent cells)
	var shore_cells: Array[Vector2i] = []
	for wc in water_cells:
		for off in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var nc: Vector2i = wc + off
			if tg.is_in_bounds(nc.x, nc.y) and not tg.is_water(nc.x, nc.y) and int(tg.get_level(nc.x, nc.y)) == int(tg.get_level(wc.x, wc.y)):
				shore_cells.append(wc)
				break
	var pool: Array[Vector2i] = shore_cells if not shore_cells.is_empty() else water_cells
	var desired: int = mini(4, pool.size())
	var step: int = maxi(1, int(floor(float(pool.size()) / float(desired))))
	for idx in range(desired):
		var c: Vector2i = pool[mini(pool.size() - 1, idx * step)]
		var ctr: Vector3 = tg.cell_center_world(c.x, c.y)
		var wy: float = tg.tier_y(int(tg.get_level(c.x, c.y))) - ValleyTerrainGrid.WATER_DROP
		var sz_tier: float = [0.28, 0.38, 0.48, 0.34][idx % 4]
		var fish_n := _build_fish_shadow_node(c, sz_tier, idx)
		fish_n.position = Vector3(ctr.x, wy - 0.05, ctr.z)
		_fish_shadows_root.add_child(fish_n)
		_fish_swim_agents.append({
			"node": fish_n,
			"center": Vector3(ctr.x, wy - 0.05, ctr.z),
			"radius": minf(cell_sz * 0.28, 0.56),
			"phase": float(idx) * 1.65,
			"speed": 0.72 + float(idx % 3) * 0.18,
			"cell": c,
		})


func _build_fish_shadow_node(cell: Vector2i, length_m: float, idx: int) -> Node3D:
	var root := Node3D.new()
	root.name = "FishShadow_%d_%d" % [cell.x, cell.y]

	var vis := Node3D.new()
	vis.name = "FishVisual"
	root.add_child(vis)

	var body := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(length_m * 0.42, 0.06, length_m)
	body.mesh = bm
	body.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	body.material_override = _mat_water_shadow
	vis.add_child(body)

	var tail := MeshInstance3D.new()
	var tm := BoxMesh.new()
	tm.size = Vector3(length_m * 0.52, 0.05, length_m * 0.34)
	tail.mesh = tm
	tail.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	tail.material_override = _mat_water_shadow
	tail.position = Vector3(0.0, 0.0, -length_m * 0.62)
	vis.add_child(tail)

	var sb := StaticBody3D.new()
	sb.collision_layer = ValleyPhysicsContract.LAYER_INTERACTIVE_DEVICE
	sb.collision_mask = 0
	sb.set_meta("fish_shadow_cell", cell)
	sb.set_meta("fish_shadow_id", "fish_shadow_%d_%d_%d" % [cell.x, cell.y, idx])
	var cs := CollisionShape3D.new()
	var cbox := BoxShape3D.new()
	cbox.size = Vector3(1.75, 0.45, 1.75)
	cs.shape = cbox
	cs.position = Vector3(0.0, 0.12, 0.0)
	sb.add_child(cs)
	root.add_child(sb)
	return root


func _sync_garden_plants() -> void:
	_clear_children(_garden_root)
	if scene_loader == null or runtime == null or runtime.garden == null:
		return
	var sc_path: String = scene_loader.current_scene_path
	if sc_path.begins_with("guest://"):
		return
	var day_s: int = int(runtime.world_session.world_clock.day_serial) if (runtime.world_session != null and runtime.world_session.world_clock != null) else 1
	var bed_slot_offsets: Array[Vector3] = [
		Vector3(-0.62, 0.0, -0.22),
		Vector3(-0.20, 0.0, 0.18),
		Vector3(0.22, 0.0, -0.20),
		Vector3(0.64, 0.0, 0.20),
	]
	for puid_v in runtime.garden.plots.keys():
		var puid: String = String(puid_v)
		var plot_d: Dictionary = runtime.garden.get_plot(puid)
		if String(plot_d.get("scene_path", "")) != sc_path:
			continue
		var rec: Dictionary = scene_loader.find_record_by_uid(puid)
		if rec.is_empty() or not is_instance_valid(rec.get("node", null)):
			continue
		var pnode: Node3D = rec["node"] as Node3D
		var soil_y: float = 0.36
		var planes: Variant = rec.get("surface_planes", [])
		if planes is Array and not (planes as Array).is_empty() and (planes as Array)[0] is Dictionary:
			soil_y = float(((planes as Array)[0] as Dictionary).get("y", 0.36))
		else:
			var aabb_d: Dictionary = rec.get("aabb", {}) as Dictionary
			soil_y = float(aabb_d.get("top_y", 0.36))
			if soil_y > 0.50:
				soil_y = 0.36
		var plants: Array[Dictionary] = runtime.garden.list_plants_in_plot(puid)
		if plants.is_empty():
			continue

		var any_watered: bool = false
		for pl in plants:
			if int(pl.get("last_watered_day", -999)) >= day_s:
				any_watered = true
				break
		if any_watered and String(plot_d.get("kind", "bed")) == "bed":
			var wet := MeshInstance3D.new()
			var wm := BoxMesh.new()
			wm.size = Vector3(1.88, 0.04, 0.92)
			wet.mesh = wm
			wet.material_override = _mat_wet_soil
			wet.transform = Transform3D(pnode.global_transform.basis, pnode.global_position + Vector3(0.0, soil_y - 0.05, 0.0))
			_garden_root.add_child(wet)

		for pl in plants:
			var slot_i: int = clampi(int(pl.get("slot", 0)), 0, bed_slot_offsets.size() - 1)
			var loc_off: Vector3 = Vector3.ZERO if String(plot_d.get("kind", "")) == "pot" else bed_slot_offsets[slot_i]
			var world_off: Vector3 = pnode.global_transform.basis * loc_off
			var base_pos: Vector3 = pnode.global_position + Vector3(world_off.x, soil_y - 0.02, world_off.z)
			var sid: String = String(pl.get("species_id", "daisy"))
			var pdef: Dictionary = runtime.garden.get_species(sid)
			var req_g: int = maxi(1, int(pdef.get("growth_days", 3)))
			var done_g: int = int(pl.get("growth_days", 0))
			var prog: float = clampf(float(done_g) / float(req_g), 0.0, 1.0)
			var ready: bool = int(pl.get("yield_remaining", 0)) > 0 or prog >= 1.0
			var wilted: bool = bool(pl.get("wilted", false))
			var plant_n := _build_garden_plant_node(pl, pdef, prog, ready, wilted)
			plant_n.position = base_pos
			_garden_root.add_child(plant_n)


func _build_garden_plant_node(pl: Dictionary, pdef: Dictionary, prog: float, ready: bool, wilted: bool) -> Node3D:
	var root := Node3D.new()
	root.name = "GardenPlant_" + String(pl.get("plant_id", ""))
	var cat_s: String = String(pdef.get("category", "crop_multi"))
	var traits: Dictionary = pl.get("flower_traits", {}) as Dictionary if pl.get("flower_traits", null) is Dictionary else {}
	var flower_ramp: String = String(traits.get("primary_ramp", pdef.get("palette_ramp", "wall_cream")))
	var leaf_ramp: String = "fabric_ochre" if wilted else "foliage_meadow"

	# Watered soil mound directly beneath plant
	var mound := MeshInstance3D.new()
	var mm := BoxMesh.new()
	mm.size = Vector3(0.24, 0.05, 0.24)
	mound.mesh = mm
	mound.material_override = _get_palette_mat("wood_dark", 1)
	mound.position = Vector3(0.0, 0.02, 0.0)
	root.add_child(mound)

	if prog < 0.35:
		# Tiny twin sprout
		for sx in [-0.05, 0.05]:
			var sp := MeshInstance3D.new()
			var sm := BoxMesh.new()
			sm.size = Vector3(0.08, 0.10, 0.06)
			sp.mesh = sm
			sp.material_override = _get_palette_mat(leaf_ramp, 0)
			sp.position = Vector3(sx, 0.09, 0.0)
			sp.rotation_degrees = Vector3(0.0, 0.0, -24.0 if sx < 0.0 else 24.0)
			root.add_child(sp)
	elif prog < 0.70:
		# Leafy stem
		var stem := MeshInstance3D.new()
		var stm := BoxMesh.new()
		stm.size = Vector3(0.08, 0.24, 0.08)
		stem.mesh = stm
		stem.material_override = _get_palette_mat(leaf_ramp, 1)
		stem.position = Vector3(0.0, 0.14, 0.0)
		root.add_child(stem)
		var bush := MeshInstance3D.new()
		var bsm := BoxMesh.new()
		bsm.size = Vector3(0.24, 0.16, 0.24)
		bush.mesh = bsm
		bush.material_override = _get_palette_mat(leaf_ramp, 0)
		bush.position = Vector3(0.0, 0.24, 0.0)
		root.add_child(bush)
	else:
		# Mature / budding / flowering / fruiting
		var stem2 := MeshInstance3D.new()
		var stm2 := BoxMesh.new()
		stm2.size = Vector3(0.10, 0.30, 0.10)
		stem2.mesh = stm2
		stem2.material_override = _get_palette_mat(leaf_ramp, 1)
		stem2.position = Vector3(0.0, 0.18, 0.0)
		root.add_child(stem2)

		var bush2 := MeshInstance3D.new()
		var bsm2 := BoxMesh.new()
		bsm2.size = Vector3(0.32, 0.22, 0.32)
		bush2.mesh = bsm2
		bush2.material_override = _get_palette_mat(leaf_ramp, 0)
		bush2.position = Vector3(0.0, 0.28, 0.0)
		root.add_child(bush2)

		if cat_s == "flower" or ready:
			var bloom_r: String = flower_ramp if cat_s == "flower" else String(pdef.get("palette_ramp", "roof_berry_red"))
			var bloom := MeshInstance3D.new()
			var blm := BoxMesh.new()
			var bl_sz: float = 0.22 if ready else 0.13
			blm.size = Vector3(bl_sz, bl_sz * 0.85, bl_sz)
			bloom.mesh = blm
			bloom.material_override = _get_palette_mat(bloom_r, 0 if cat_s == "flower" else 1)
			bloom.position = Vector3(0.0, 0.42, 0.04)
			root.add_child(bloom)
			if ready and cat_s != "flower":
				var fruit2 := MeshInstance3D.new()
				var fm2 := BoxMesh.new()
				fm2.size = Vector3(0.13, 0.12, 0.13)
				fruit2.mesh = fm2
				fruit2.material_override = _get_palette_mat(bloom_r, 1)
				fruit2.position = Vector3(-0.11, 0.33, -0.07)
				root.add_child(fruit2)
	return root


func _clear_bobbers() -> void:
	for k in _bobber_rigs.keys():
		var rig: Dictionary = _bobber_rigs[k]
		var n: Node3D = rig.get("root", null) as Node3D
		if n != null and is_instance_valid(n):
			n.queue_free()
	_bobber_rigs.clear()


func _process(delta: float) -> void:
	var dt: float = minf(delta, 0.1)
	if dt <= 0.0:
		return

	_tick_cooking_simmer_fx(dt)

	# 1. Swim pond fish visuals inside stationary cell colliders (zero physics broadphase BVH churn!)
	for fa in _fish_swim_agents:
		var fn: Node3D = fa.get("node", null) as Node3D
		if fn == null or not is_instance_valid(fn):
			continue
		var vis_n: Node3D = fn.get_node_or_null("FishVisual") as Node3D
		var target_n: Node3D = vis_n if vis_n != null else fn
		var ph: float = float(fa["phase"]) + dt * float(fa["speed"])
		fa["phase"] = ph
		var r: float = float(fa["radius"])
		var lx: float = cos(ph) * r
		var lz: float = sin(ph * 1.4) * r * 0.72
		var dx: float = -sin(ph) * r
		var dz: float = cos(ph * 1.4) * r * 0.72 * 1.4
		if vis_n != null:
			vis_n.position = Vector3(lx, 0.0, lz)
		else:
			var ctr: Vector3 = fa["center"]
			fn.position = Vector3(ctr.x + lx, ctr.y, ctr.z + lz)
		if absf(dx) + absf(dz) > 0.001:
			target_n.rotation.y = atan2(dx, dz)

	# 2. Tree shake wobble (fast skip when idle)
	if not _tree_shakes.is_empty():
		_tick_tree_shakes(dt)
	if (runtime != null and runtime.fishing != null and not runtime.fishing.casts.is_empty()) or not _bobber_rigs.is_empty():
		_sync_fishing_bobbers(dt)


func _tick_tree_shakes(dt: float) -> void:
	var done_shakes: Array[String] = []
	for uid in _tree_shakes.keys():
		var rec: Dictionary = _tree_shakes[uid]
		var tnode: Node3D = rec.get("node", null) as Node3D
		if tnode == null or not is_instance_valid(tnode):
			done_shakes.append(String(uid))
			continue
		var t: float = float(rec["t"]) + dt
		var dur: float = float(rec["dur"])
		rec["t"] = t
		if t >= dur:
			tnode.rotation.z = float(rec["orig_rot_z"])
			done_shakes.append(String(uid))
		else:
			var decay: float = 1.0 - (t / dur)
			tnode.rotation.z = float(rec["orig_rot_z"]) + sin(t * 42.0) * 0.065 * decay
	for dk in done_shakes:
		_tree_shakes.erase(dk)


func _sync_fishing_bobbers(dt: float) -> void:
	if runtime == null or runtime.fishing == null or scene_loader == null:
		return
	var sc_path: String = scene_loader.current_scene_path
	var active_ids: Dictionary = {}
	for cast_id_v in runtime.fishing.casts.keys():
		var cast_id: String = String(cast_id_v)
		var c: Dictionary = runtime.fishing.casts[cast_id]
		var ph: String = String(c.get("phase", "ended"))
		if ph in ["ended", "walking_to_shore"] or String(c.get("scene_path", "")) != sc_path:
			continue
		active_ids[cast_id] = true
		var rig: Dictionary = _ensure_bobber_rig(cast_id)
		var b_node: Node3D = rig["bobber"] as Node3D
		var line_node: MeshInstance3D = rig["line"] as MeshInstance3D
		var splash_node: Node3D = rig["splash"] as Node3D

		var wp: Vector3 = _resolve_cast_water_pos(c)
		var y_off: float = 0.0
		var el: float = float(c.get("phase_elapsed", 0.0))
		if ph == "nibbling":
			y_off = 0.06 - 0.035 * absf(sin(el * 12.0))
		elif ph == "biting":
			y_off = 0.035 - 0.025 * sin(el * 20.0)
		elif ph == "reeling":
			y_off = 0.08 + 0.06 * sin(el * 18.0)
		elif ph == "landed":
			y_off = 0.48 * sin(clampf(el / 0.6, 0.0, 1.0) * PI)
		else:
			y_off = 0.09 + 0.025 * sin(float(Time.get_ticks_msec()) * 0.004)
		var bob_pos := Vector3(wp.x, wp.y + y_off, wp.z)
		b_node.position = bob_pos
		splash_node.visible = (ph in ["nibbling", "biting", "reeling"])
		if splash_node.visible:
			splash_node.position = Vector3(wp.x, wp.y + 0.06, wp.z)
			var sp_s: float = 1.0 + 0.35 * sin(float(Time.get_ticks_msec()) * 0.02)
			splash_node.scale = Vector3(sp_s, 1.0, sp_s)

		var rod_tip: Vector3 = _resolve_actor_rod_tip(String(c.get("actor_id", "")), bob_pos)
		var span: Vector3 = bob_pos - rod_tip
		var dist: float = span.length()
		if dist > 0.05:
			line_node.visible = true
			line_node.position = (rod_tip + bob_pos) * 0.5
			line_node.scale = Vector3(1.0, dist, 1.0)
			var up_dir: Vector3 = span / dist
			var right_v: Vector3 = up_dir.cross(Vector3.FORWARD)
			if right_v.length_squared() < 0.001:
				right_v = up_dir.cross(Vector3.RIGHT)
			right_v = right_v.normalized()
			var fwd_v: Vector3 = right_v.cross(up_dir).normalized()
			line_node.basis = Basis(right_v, up_dir, fwd_v)
		else:
			line_node.visible = false

	var stale_ids: Array[String] = []
	for k in _bobber_rigs.keys():
		if not active_ids.has(String(k)):
			stale_ids.append(String(k))
	for sk in stale_ids:
		var r_old: Dictionary = _bobber_rigs[sk]
		var rn: Node3D = r_old.get("root", null) as Node3D
		if rn != null and is_instance_valid(rn):
			rn.queue_free()
		_bobber_rigs.erase(sk)


func _ensure_bobber_rig(cast_id: String) -> Dictionary:
	if _bobber_rigs.has(cast_id):
		return _bobber_rigs[cast_id]
	var root := Node3D.new()
	root.name = "BobberRig_" + cast_id
	_bobbers_root.add_child(root)

	var bobber_wrap := Node3D.new()
	root.add_child(bobber_wrap)
	var b_top := MeshInstance3D.new()
	var bm_t := BoxMesh.new()
	bm_t.size = Vector3(0.22, 0.16, 0.22)
	b_top.mesh = bm_t
	b_top.material_override = _mat_bobber_top
	b_top.position = Vector3(0.0, 0.09, 0.0)
	bobber_wrap.add_child(b_top)

	var b_bot := MeshInstance3D.new()
	var bm_b := BoxMesh.new()
	bm_b.size = Vector3(0.18, 0.12, 0.18)
	b_bot.mesh = bm_b
	b_bot.material_override = _mat_bobber_bot
	b_bot.position = Vector3(0.0, -0.02, 0.0)
	bobber_wrap.add_child(b_bot)

	var line_mi := MeshInstance3D.new()
	var lm := BoxMesh.new()
	lm.size = Vector3(0.065, 1.0, 0.065)
	line_mi.mesh = lm
	line_mi.material_override = _mat_line
	root.add_child(line_mi)

	var splash := Node3D.new()
	splash.visible = false
	for off in [Vector3(0.28, 0, 0), Vector3(-0.28, 0, 0), Vector3(0, 0, 0.28), Vector3(0, 0, -0.28)]:
		var drop := MeshInstance3D.new()
		var dm := BoxMesh.new()
		dm.size = Vector3(0.14, 0.06, 0.14)
		drop.mesh = dm
		drop.material_override = _mat_splash
		drop.position = off
		splash.add_child(drop)
	root.add_child(splash)

	var rig := {
		"root": root,
		"bobber": bobber_wrap,
		"line": line_mi,
		"splash": splash,
	}
	_bobber_rigs[cast_id] = rig
	return rig


func _resolve_cast_water_pos(c: Dictionary) -> Vector3:
	var wc_v: Variant = c.get("water_cell", Vector2i.ZERO)
	var tg = game.get("terrain_grid") if game != null else null
	if tg != null and bool(tg.get("is_active")) and wc_v is Vector2i:
		var wc: Vector2i = wc_v as Vector2i
		if tg.is_in_bounds(wc.x, wc.y):
			var ctr: Vector3 = tg.cell_center_world(wc.x, wc.y)
			var wy: float = tg.tier_y(int(tg.get_level(wc.x, wc.y))) - ValleyTerrainGrid.WATER_DROP
			return Vector3(ctr.x, wy, ctr.z)
	var sp: Vector3 = c["shore_pos"] if c.get("shore_pos", null) is Vector3 else Vector3(-8.0, 0.0, 4.0)
	return Vector3(sp.x, -0.20, sp.z)


func _resolve_actor_rod_tip(actor_id: String, fallback_wp: Vector3) -> Vector3:
	if scene_loader != null and not actor_id.is_empty():
		var low: String = actor_id.to_lower()
		for act in scene_loader.resident_actors:
			if is_instance_valid(act) and act.char_id.to_lower() == low:
				var dir_to_w: Vector3 = fallback_wp - act.global_position
				dir_to_w.y = 0.0
				var fwd: Vector3 = dir_to_w.normalized() if dir_to_w.length_squared() > 0.01 else Vector3.FORWARD
				return act.global_position + fwd * 0.95 + Vector3(0.0, 1.52, 0.0)
	return fallback_wp + Vector3(1.2, 1.6, -0.8)


func _tick_cooking_simmer_fx(dt: float) -> void:
	if _cooking_fx_root == null or scene_loader == null or runtime == null or runtime.cooking == null:
		return
	var active_stations: Dictionary = {}
	var cur_sc: String = scene_loader.current_scene_path
	for did_k in runtime.cooking.active_dishes.keys():
		var d: Dictionary = runtime.cooking.active_dishes[did_k]
		if String(d.get("status", "")) == "cooking" and String(d.get("scene_path", "")) == cur_sc:
			var suid: String = String(d.get("station_uid", ""))
			if not suid.is_empty():
				active_stations[suid] = d
	for suid_k in active_stations.keys():
		var s_uid: String = String(suid_k)
		var st_rec: Dictionary = scene_loader.find_record_by_uid(s_uid)
		if st_rec.is_empty() or not is_instance_valid(st_rec.get("node", null)):
			continue
		var st_node: Node3D = st_rec["node"] as Node3D
		if not _cooking_rigs.has(s_uid):
			var rig_root := Node3D.new()
			rig_root.name = "CookSimmer_" + s_uid
			var pot_mi := MeshInstance3D.new()
			var pot_m := BoxMesh.new()
			pot_m.size = Vector3(0.42, 0.26, 0.42)
			pot_mi.mesh = pot_m
			pot_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			pot_mi.material_override = _get_palette_mat("roof_terracotta", 1)
			pot_mi.position = Vector3(0.0, 0.52, 0.0)
			rig_root.add_child(pot_mi)
			var puffs: Array[MeshInstance3D] = []
			for pi in range(3):
				var p_mi := MeshInstance3D.new()
				var pm := BoxMesh.new()
				pm.size = Vector3(0.16, 0.14, 0.16)
				p_mi.mesh = pm
				p_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				p_mi.material_override = _mat_splash
				rig_root.add_child(p_mi)
				puffs.append(p_mi)
			_cooking_fx_root.add_child(rig_root)
			_cooking_rigs[s_uid] = {"root": rig_root, "puffs": puffs, "t": 0.0}
		var rig: Dictionary = _cooking_rigs[s_uid]
		var r_node: Node3D = rig["root"] as Node3D
		var bid_s: String = String((st_rec.get("data", {}) as Dictionary).get("id", "")).to_lower()
		var base_y_off: float = 0.08 if "campfire" in bid_s else 0.56
		r_node.global_position = st_node.global_position + Vector3(0.0, base_y_off, 0.0)
		var next_t: float = float(rig["t"]) + dt
		rig["t"] = next_t
		var puff_arr: Array = rig["puffs"] as Array
		for pi2 in range(puff_arr.size()):
			var puff_mi: MeshInstance3D = puff_arr[pi2] as MeshInstance3D
			var cyc: float = fposmod(next_t * 0.85 + float(pi2) * 0.333, 1.0)
			puff_mi.position = Vector3(sin(next_t * 2.4 + float(pi2) * 2.1) * 0.12, 0.72 + cyc * 0.85, cos(next_t * 2.0 + float(pi2)) * 0.08)
			var sc_f: float = sin(cyc * PI)
			puff_mi.scale = Vector3.ONE * maxf(0.15, sc_f)
	var stale_st: Array[String] = []
	for ex_k in _cooking_rigs.keys():
		if not active_stations.has(ex_k):
			stale_st.append(String(ex_k))
	for sk in stale_st:
		var old_r: Dictionary = _cooking_rigs[sk]
		if is_instance_valid(old_r.get("root", null)):
			(old_r["root"] as Node3D).queue_free()
		_cooking_rigs.erase(sk)


func _sample_ground_y(wx: float, wz: float, fallback_y: float = 0.0) -> float:
	if game != null and game.get("terrain_grid") != null:
		var tg = game.get("terrain_grid")
		if bool(tg.get("is_active")) and tg.has_method("get_surface_height_at"):
			return float(tg.call("get_surface_height_at", wx, wz))
	return fallback_y
