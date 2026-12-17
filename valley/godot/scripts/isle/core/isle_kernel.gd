extends Node
class_name IsleKernel
## Composition root for MaiValley ACNH Baseline (--isle mode in M0, default formal world from M1).
## Strictly kept compact (<= 600 lines); orchestrates L1-L7 Isle services without touching
## legacy ValleyGameplayRuntime or legacy valley_pocket_hud.gd.

const IsleRngScript = preload("res://scripts/isle/core/isle_rng.gd")
const IsleEventBusScript = preload("res://scripts/isle/core/isle_event_bus.gd")
const IsleSaveScript = preload("res://scripts/isle/core/isle_save.gd")
const IsleSessionScript = preload("res://scripts/isle/core/isle_session.gd")
const IsleTileMapScript = preload("res://scripts/isle/world/isle_tile_map.gd")
const IsleIslandGenScript = preload("res://scripts/isle/world/isle_island_gen.gd")
const IsleTerrainChunksScript = preload("res://scripts/isle/world/isle_terrain_chunks.gd")
const IsleTileNavScript = preload("res://scripts/isle/world/isle_tile_nav.gd")
const IsleCameraRigScript = preload("res://scripts/isle/player/isle_camera_rig.gd")
const IslePlayerControllerScript = preload("res://scripts/isle/player/isle_player_controller.gd")

var game: Node = null
var event_bus: IsleEventBusScript
var save_store: IsleSaveScript
var session: IsleSessionScript
var tile_map: IsleTileMapScript
var terrain_chunks: IsleTerrainChunksScript
var tile_nav: IsleTileNavScript
var camera_rig: IsleCameraRigScript
var player_controller: IslePlayerControllerScript
var player_actor: ValleyResidentActor = null

var _world_root: Node3D = null
var _props_root: Node3D = null
var _rendered_prop_acres: Dictionary = {} # Vector2i -> Node3D
var _is_booted: bool = false


func boot(p_game: Node, args: PackedStringArray = PackedStringArray(), p_custom_save_root: String = "") -> Dictionary:
	game = p_game
	event_bus = IsleEventBusScript.new()
	save_store = IsleSaveScript.new(p_custom_save_root) if not p_custom_save_root.is_empty() else IsleSaveScript.new()
	session = IsleSessionScript.new(save_store, event_bus)

	var slot := "default"
	var seed_v := 20260501
	var layout_idx := 0
	var hemi := "north"
	var volatile := false
	for a in args:
		if a == "--volatile-world":
			volatile = true
		elif a.begins_with("--isle-slot="):
			slot = a.substr("--isle-slot=".length())
		elif a.begins_with("--isle-seed="):
			seed_v = int(a.substr("--isle-seed=".length()))
		elif a.begins_with("--isle-layout="):
			layout_idx = int(a.substr("--isle-layout=".length()))
		elif a.begins_with("--isle-hemi="):
			hemi = a.substr("--isle-hemi=".length())
	session.volatile_mode = volatile

	tile_map = IsleTileMapScript.new()
	session.register_module("tile_map", tile_map)

	var open_res := session.open_or_create(slot, seed_v)
	if not bool(open_res.get("ok", false)):
		return open_res
	if bool(open_res.get("is_new", false)) or tile_map.landmarks.is_empty():
		var gen_res := session.commit_op("system", "generate_island", func() -> Dictionary:
			IsleIslandGenScript.generate_island(tile_map, session.world_seed, layout_idx, hemi, "晴风岛")
			return {"ok": true}
		)
		if not bool(gen_res.get("ok", false)):
			return gen_res

	tile_nav = IsleTileNavScript.new()
	tile_nav.setup(tile_map)

	_mount_scene_objects()
	_is_booted = true
	return {"ok": true, "slot": slot, "seed": session.world_seed, "layout_id": tile_map.layout_id}


func _mount_scene_objects() -> void:
	var sub_vp: SubViewport = game.get("sub_viewport") as SubViewport if game != null else null
	var loader: ValleySceneLoader = game.get("scene_loader") as ValleySceneLoader if game != null else null
	var cat: ValleyCatalog = game.get("catalog") as ValleyCatalog if game != null else null
	var old_tg: Node = game.get("terrain_grid") as Node if game != null else null
	var old_flat: Node = game.get("flat_ground_root") as Node if game != null else null
	var old_flora: Node = game.get("flora_scatter") as Node if game != null else null
	var mat_g: ShaderMaterial = game.get("mat_ground_shared") as ShaderMaterial if game != null else null

	if loader != null:
		loader.clear_scene()
	if old_tg != null and old_tg.has_method("deactivate"):
		old_tg.call("deactivate")
	if old_flat is Node3D:
		(old_flat as Node3D).visible = false
	if old_flora is Node3D:
		(old_flora as Node3D).visible = false

	# Hide & pause legacy gameplay/HUD/autonomy cleanly while in --isle strangler mode
	var legacy_hud: CanvasItem = game.get("pocket_hud") as CanvasItem if game != null else null
	if legacy_hud != null:
		legacy_hud.visible = false
	var legacy_ci: Node = game.get("command_input") as Node if game != null else null
	if legacy_ci != null:
		legacy_ci.set_process(false)
		legacy_ci.set_process_unhandled_input(false)
	var legacy_rt: Node = game.get("gameplay_runtime") as Node if game != null else null
	if legacy_rt != null:
		legacy_rt.set_process(false)
		var lwv: Variant = legacy_rt.get("world_visuals")
		if lwv is Node:
			(lwv as Node).set_process(false)
			(lwv as Node).visible = false
	var legacy_auto: Node = game.get("autonomy_director") as Node if game != null else null
	if legacy_auto != null:
		legacy_auto.set_process(false)

	_world_root = Node3D.new()
	_world_root.name = "IsleWorldRoot"
	if sub_vp != null:
		sub_vp.add_child(_world_root)
	else:
		add_child(_world_root)

	terrain_chunks = IsleTerrainChunksScript.new()
	terrain_chunks.name = "IsleTerrainChunks"
	_world_root.add_child(terrain_chunks)
	terrain_chunks.setup(tile_map, cat, mat_g)

	_props_root = Node3D.new()
	_props_root.name = "IslePropsRoot"
	_world_root.add_child(_props_root)

	var spawn_arr: Array = tile_map.landmarks.get("spawn_tile", [56, 63]) as Array
	var spawn_c := Vector2i(int(spawn_arr[0]), int(spawn_arr[1])) if spawn_arr.size() >= 2 else Vector2i(56, 63)
	var spawn_acre := IsleTileMapScript.cell_to_acre(spawn_c.x, spawn_c.y)
	terrain_chunks.set_active_window(spawn_acre, 1)
	_sync_active_acre_props(spawn_acre, 1)

	# Spawn direct-control Player Avatar using ValleyResidentActor + ValleyCharacterRegistry
	var spawn_w := tile_map.cell_center_world(spawn_c.x, spawn_c.y)
	player_actor = _spawn_player_avatar(spawn_w, cat, loader)

	camera_rig = IsleCameraRigScript.new()
	camera_rig.name = "IsleCameraRig"
	add_child(camera_rig)
	camera_rig.setup(game, player_actor)

	player_controller = IslePlayerControllerScript.new()
	player_controller.name = "IslePlayerController"
	add_child(player_controller)
	player_controller.setup(game, player_actor, tile_map, tile_nav, terrain_chunks, camera_rig, event_bus)

	event_bus.player_moved_acre.connect(_on_player_moved_acre)

	if game != null:
		game.set("cam_yaw_deg", 0.0)
		game.set("cam_base_yaw_deg", 0.0)
		if game.has_method("set_solar_hour"):
			game.call("set_solar_hour", 10.5)
		if game.has_method("_resolve_visual_season_state"):
			var st: Dictionary = game.call("_resolve_visual_season_state", false, "clear_pollen", "meadow_summer") as Dictionary
			terrain_chunks.apply_season_state(String(st.get("season", "summer")), float(st.get("snow_cover", 0.0)))


func _spawn_player_avatar(spawn_pos: Vector3, cat: ValleyCatalog, loader: ValleySceneLoader) -> ValleyResidentActor:
	var reg: ValleyCharacterRegistry = loader.character_registry if (loader != null and loader.character_registry != null) else ValleyCharacterRegistry.get_shared(cat)
	var rec: Dictionary = reg.get_character_record("clover", true) if reg != null else {}
	var act := ValleyResidentActor.new()
	act.name = "IslePlayerAvatar"
	_world_root.add_child(act)
	var pitch_d := float(game.get("cam_pitch_deg")) if game != null else -31.0
	var yaw_d := float(game.get("cam_yaw_deg")) if game != null else 0.0
	if not rec.is_empty():
		var p_rec := rec.duplicate(true)
		p_rec["id"] = "player"
		p_rec["name"] = "岛民代表"
		act.setup_resident_from_record(p_rec, spawn_pos, {}, pitch_d, yaw_d, false)
	else:
		act.setup_resident("res://assets/characters/clover_front.png", spawn_pos, {}, pitch_d, yaw_d, reg)
	act.set_meta("controller", "player")
	return act


func _on_player_moved_acre(acre: Vector2i) -> void:
	_sync_active_acre_props(acre, 1)


func _sync_active_acre_props(center_acre: Vector2i, radius: int = 1) -> void:
	if _props_root == null or tile_map == null:
		return
	var wanted: Dictionary = {}
	for az in range(maxi(0, center_acre.y - radius), mini(IsleTileMapScript.ACRES_Z, center_acre.y + radius + 1)):
		for ax in range(maxi(0, center_acre.x - radius), mini(IsleTileMapScript.ACRES_X, center_acre.x + radius + 1)):
			var key := Vector2i(ax, az)
			wanted[key] = true
			if not _rendered_prop_acres.has(key):
				_build_props_for_acre(ax, az)
			else:
				(_rendered_prop_acres[key] as Node3D).visible = true
	for ak in _rendered_prop_acres.keys():
		if not wanted.has(ak):
			var n: Node3D = _rendered_prop_acres[ak] as Node3D
			if n != null and is_instance_valid(n):
				n.visible = false


func _build_props_for_acre(ax: int, az: int) -> void:
	var key := Vector2i(ax, az)
	var holder := Node3D.new()
	holder.name = "PropsAcre_%d_%d" % [ax, az]
	_props_root.add_child(holder)
	_rendered_prop_acres[key] = holder

	var cat: ValleyCatalog = game.get("catalog") as ValleyCatalog if game != null else null
	var mat_pal: Material = cat.get_surface_material("palette", "warm", {}, false) if cat != null else null
	var x0 := ax * IsleTileMapScript.ACRE_SIZE
	var z0 := az * IsleTileMapScript.ACRE_SIZE
	var x1 := x0 + IsleTileMapScript.ACRE_SIZE
	var z1 := z0 + IsleTileMapScript.ACRE_SIZE

	for pid_k in tile_map.placements.keys():
		var p: Dictionary = tile_map.placements[pid_k] as Dictionary
		var cx := int(p.get("cx", 0))
		var cz := int(p.get("cz", 0))
		if cx < x0 or cx >= x1 or cz < z0 or cz >= z1:
			continue
		var wp := tile_map.cell_center_world(cx, cz)
		var kind := String(p.get("kind", ""))
		var node := _make_procedural_world_prop(kind, p, cat, mat_pal)
		if node != null:
			node.position = wp
			holder.add_child(node)


func _make_procedural_world_prop(kind: String, p: Dictionary, cat: ValleyCatalog, mat_pal: Material) -> Node3D:
	# Always instantiate via MaiValley's native 3-branch HD-2D catalog pipeline (UGC / PaletteMesh / GLB)
	var block_id := ""
	match kind:
		"rock": block_id = "env_mossy_boulders"
		"fruit_tree": block_id = "tree_apple_lowpoly"
		"hardwood_tree": block_id = "tree_oak_lowpoly"
		"cedar_tree": block_id = "tree_pine_lowpoly"
		"flower": block_id = "env_wildflower_patch"
		"weed": block_id = "env_bush_hydrangea"
		_: return null

	if cat != null and not block_id.is_empty():
		var b_meta: Dictionary = cat.get_block(block_id)
		var glass_mode := String(b_meta.get("glass_mode", "warm"))
		var remap_dict: Dictionary = cat.resolve_effective_remap(block_id, String(p.get("variant", "default")), {})
		var inst: Node3D = null
		if cat.is_ugc_procedural(block_id):
			var ugc_pkg: Dictionary = UgcProceduralAssetBuilder.instantiate_ugc_node(cat, b_meta, int(b_meta.get("default_seed", 101)), {}, remap_dict, false)
			inst = ugc_pkg.get("node", null) as Node3D
		elif cat.is_palette_mesh(block_id):
			var pm_mesh: ArrayMesh = cat.get_palette_array_mesh(block_id)
			if pm_mesh != null:
				inst = ValleyPaletteMesh.instantiate_palette_mesh_node(cat, pm_mesh, glass_mode, remap_dict, false)
		else:
			var packed: PackedScene = cat.get_cached_glb_scene(block_id)
			if packed != null:
				inst = packed.instantiate() as Node3D
				if inst != null:
					ValleySceneLoader.bind_block_materials_with_catalog(cat, inst, glass_mode, remap_dict, false, false)
		if inst != null:
			inst.name = String(p.get("id", kind))
			if kind == "weed":
				inst.scale = Vector3(0.46, 0.38, 0.46)
			elif kind == "flower":
				inst.scale = Vector3(0.85, 0.85, 0.85)
			return inst

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var uv := func(r: String) -> Vector2:
		return cat.get_ramp_uv(r) if cat != null else Vector2(0.5, 0.5)
	_box(st, Vector3(0.0, 0.40, 0.0), Vector3(0.90, 0.80, 0.90), uv.call("stone_field"))
	var mi := MeshInstance3D.new()
	mi.name = String(p.get("id", kind))
	mi.mesh = st.commit()
	if mat_pal != null:
		mi.material_override = mat_pal
	return mi


func _box(st: SurfaceTool, c: Vector3, sz: Vector3, uv: Vector2) -> void:
	var hx := sz.x * 0.5
	var hy := sz.y * 0.5
	var hz := sz.z * 0.5
	var v000 := c + Vector3(-hx, -hy, -hz); var v100 := c + Vector3(hx, -hy, -hz)
	var v110 := c + Vector3(hx, hy, -hz); var v010 := c + Vector3(-hx, hy, -hz)
	var v001 := c + Vector3(-hx, -hy, hz); var v101 := c + Vector3(hx, -hy, hz)
	var v111 := c + Vector3(hx, hy, hz); var v011 := c + Vector3(-hx, hy, hz)
	_quad(st, v010, v110, v111, v011, Vector3.UP, uv)
	_quad(st, v001, v101, v111, v011, Vector3(0, 0, 1), uv)
	_quad(st, v100, v000, v010, v110, Vector3(0, 0, -1), uv)
	_quad(st, v101, v100, v110, v111, Vector3(1, 0, 0), uv)
	_quad(st, v000, v001, v011, v010, Vector3(-1, 0, 0), uv)


func _quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, n: Vector3, uv: Vector2) -> void:
	st.set_color(Color.WHITE)
	st.set_normal(n)
	st.set_uv(uv)
	st.add_vertex(a); st.add_vertex(b); st.add_vertex(c)
	st.add_vertex(a); st.add_vertex(c); st.add_vertex(d)
