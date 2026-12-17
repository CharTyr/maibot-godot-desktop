extends Node3D
class_name IsleWorldProps
## Procedural HD-2D 3D renderer for MaiValley ACNH landmarks, active-acre trees/rocks/weeds/items,
## OutdoorBuildingBuilder multi-stage houses & shops (with stone plinths & 1.0x GLB doors/windows),
## prop_camp_tent pavilions, unique ValleyCharacterMaker NPCs, 3D fishing line & ripples,
## animated mailbox red flag, and parabolic fruit drop arcs.

const IsleTileMapScript = preload("res://scripts/isle/world/isle_tile_map.gd")
const IsleContentDBScript = preload("res://scripts/isle/core/isle_content_db.gd")
const IsleOnboardingScript = preload("res://scripts/isle/facilities/isle_onboarding.gd")
const IsleItemModelForgeScript = preload("res://scripts/isle/world/isle_item_model_forge.gd")
const IsleBugGeneratorScript = preload("res://scripts/isle/world/isle_bug_generator.gd")
const IsleVillagerHousesScript = preload("res://scripts/isle/social/isle_villager_houses.gd")
const CharacterMakerScript = preload("res://scripts/valley_character_maker.gd")

var tile_map: IsleTileMapScript
var catalog: ValleyCatalog
var db: IsleContentDBScript

var _landmarks_root: Node3D
var _props_root: Node3D
var _bridges_root: Node3D
var _flora_root: Node3D
var _npcs_root: Node3D
var _critters_root: Node3D
var _fx_root: Node3D
var _ghost_node: Node3D
var _seaplane_node: Node3D
var _seaplane_propeller: Node3D
var _campfire_flame: Node3D
var _campfire_light: OmniLight3D
var _island_flag_pivot: Node3D = null
var _island_flag_mi: MeshInstance3D = null
var _bridge_nodes: Dictionary = {} # bridge_id -> Node3D
var _town_hall_ref: Variant = null
var _villagers_ref: Variant = null
var _bobber_node: Node3D
var _fishing_line_mi: MeshInstance3D
var _splash_ring_a: MeshInstance3D
var _splash_ring_b: MeshInstance3D
var _balloon_node: Node3D
var _balloon_shadow: Node3D
var _mailbox_flag_pivot: Node3D = null
var _mailbox_flag_raised: bool = false

var _prop_nodes: Dictionary = {} # placement_id -> Node3D
var _acre_flora_nodes: Dictionary = {} # Vector2i acre -> Node3D
var _npc_actors: Dictionary = {} # npc_id -> ValleyResidentActor
var _fish_nodes: Dictionary = {} # shadow_uid -> Node3D
var _bug_nodes: Dictionary = {} # bug_uid -> Node3D
var _shake_anims: Dictionary = {} # placement_id -> float remaining_sec
var _drop_arcs: Array[Dictionary] = [] # [{node, start, end, t, dur}]
var _craft_puffs: Array[Dictionary] = [] # [{node, vel, t, dur}]
var _building_footprints: Array[Vector4] = [] # [cx, cz, hx, hz] for meadow_grass bldg_rects/shelter_rects!
var _mat_palette: ShaderMaterial
var _mat_line: StandardMaterial3D
var _mat_splash: StandardMaterial3D
var _time_acc: float = 0.0
var _last_center_acre: Vector2i = Vector2i(-99, -99)
var _last_cam_pitch: float = -28.5
var _last_cam_yaw: float = 0.0


func setup(p_tile_map: IsleTileMapScript, p_catalog: ValleyCatalog, p_db: IsleContentDBScript) -> void:
	tile_map = p_tile_map
	catalog = p_catalog
	db = p_db
	if catalog != null:
		_mat_palette = catalog.get_surface_material("palette", "warm", {}, false)
	_mat_line = StandardMaterial3D.new()
	_mat_line.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_mat_line.albedo_color = Color("#FAF8F0")
	_mat_splash = StandardMaterial3D.new()
	_mat_splash.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_mat_splash.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_mat_splash.albedo_color = Color(0.98, 0.97, 0.94, 0.72)

	_landmarks_root = Node3D.new()
	_landmarks_root.name = "IsleLandmarks"
	add_child(_landmarks_root)
	_props_root = Node3D.new()
	_props_root.name = "IsleDynamicProps"
	add_child(_props_root)
	_bridges_root = Node3D.new()
	_bridges_root.name = "IsleBridges3D"
	add_child(_bridges_root)
	_flora_root = Node3D.new()
	_flora_root.name = "IsleAmbientFlora"
	add_child(_flora_root)
	_npcs_root = Node3D.new()
	_npcs_root.name = "IsleNpcs"
	add_child(_npcs_root)
	_critters_root = Node3D.new()
	_critters_root.name = "IsleLivingCritters"
	add_child(_critters_root)
	_fx_root = Node3D.new()
	_fx_root.name = "IsleWorldFx"
	add_child(_fx_root)


func sync_npcs_to_camera(pitch_deg: float, yaw_deg: float) -> void:
	_last_cam_pitch = pitch_deg
	_last_cam_yaw = yaw_deg
	for nid in _npc_actors.keys():
		var a: ValleyResidentActor = _npc_actors[nid] as ValleyResidentActor
		if a != null and is_instance_valid(a):
			a.sync_to_camera(pitch_deg, yaw_deg)


func get_npc_actor(npc_id: String) -> ValleyResidentActor:
	if _npc_actors.has(npc_id) and is_instance_valid(_npc_actors[npc_id]):
		return _npc_actors[npc_id] as ValleyResidentActor
	return null


func set_mailbox_flag_raised(raised: bool) -> void:
	_mailbox_flag_raised = raised
	if _mailbox_flag_pivot != null and is_instance_valid(_mailbox_flag_pivot):
		_mailbox_flag_pivot.rotation_degrees.z = -4.0 if raised else 82.0


func spawn_drop_arc(start_world: Vector3, end_world: Vector3, item_id: String) -> void:
	if _fx_root == null or DisplayServer.get_name() == "headless":
		return
	var node := IsleItemModelForgeScript.build_item_model(item_id, db, catalog)
	node.scale = Vector3.ONE * 0.78
	node.position = start_world
	_fx_root.add_child(node)
	_drop_arcs.append({"node": node, "start": start_world, "end": end_world, "t": 0.0, "dur": 0.48})


func spawn_craft_puffs(world_pos: Vector3) -> void:
	if _fx_root == null or DisplayServer.get_name() == "headless":
		return
	for i in range(4):
		var ang := float(i) * TAU / 4.0 + 0.4
		var pf := _make_box_mesh(Vector3(0.28, 0.28, 0.28), Color("#FAF4E6", 0.86), true)
		pf.position = world_pos + Vector3(cos(ang) * 0.22, 0.75, sin(ang) * 0.22)
		_fx_root.add_child(pf)
		_craft_puffs.append({
			"node": pf,
			"vel": Vector3(cos(ang) * 0.55, 1.35 + float(i % 2) * 0.35, sin(ang) * 0.55),
			"t": 0.0,
			"dur": 0.62,
		})


func sync_ground_building_rects(mat_ground: ShaderMaterial, player_pos: Vector3) -> void:
	## Uploads up to 8 nearby buildings into meadow_grass.gdshader's bldg_rects & shelter_rects
	## so wall-root moss/contact transition & roof eaves snow shelter render naturally!
	if mat_ground == null:
		return
	var sorted := _building_footprints.duplicate()
	sorted.sort_custom(func(a: Vector4, b: Vector4) -> bool:
		var da := Vector2(a.x - player_pos.x, a.y - player_pos.z).length_squared()
		var db_sq := Vector2(b.x - player_pos.x, b.y - player_pos.z).length_squared()
		return da < db_sq
	)
	var b_arr: Array[Vector4] = []
	var b_axes: Array[Vector2] = []
	var s_arr: Array[Vector4] = []
	var s_axes: Array[Vector2] = []
	var lim := mini(8, sorted.size())
	for i in range(lim):
		var v: Vector4 = sorted[i] as Vector4
		b_arr.append(v)
		b_axes.append(Vector2(1.0, 0.0))
		s_arr.append(Vector4(v.x, v.y, v.z + 0.55, v.w + 0.55))
		s_axes.append(Vector2(1.0, 0.0))
	while b_arr.size() < 8:
		b_arr.append(Vector4(9999.0, 9999.0, 0.1, 0.1))
		b_axes.append(Vector2(1.0, 0.0))
	while s_arr.size() < 20:
		s_arr.append(Vector4(9999.0, 9999.0, 0.1, 0.1))
		s_axes.append(Vector2(1.0, 0.0))
	mat_ground.set_shader_parameter("bldg_count", lim)
	mat_ground.set_shader_parameter("bldg_rects", b_arr)
	mat_ground.set_shader_parameter("footprint_axis", b_axes)
	mat_ground.set_shader_parameter("shelter_count", lim)
	mat_ground.set_shader_parameter("shelter_rects", s_arr)
	mat_ground.set_shader_parameter("shelter_axes", s_axes)


func rebuild_landmarks(onboarding: IsleOnboardingScript, town_hall: Variant = null, villagers: Variant = null, is_tour_island: bool = false) -> void:
	if town_hall != null:
		_town_hall_ref = town_hall
	if villagers != null:
		_villagers_ref = villagers
	for ch in _landmarks_root.get_children():
		ch.free()
	_seaplane_node = null
	_seaplane_propeller = null
	_campfire_flame = null
	_campfire_light = null
	_island_flag_pivot = null
	_island_flag_mi = null
	if tile_map == null:
		return
	if is_tour_island:
		_build_tour_island_dock_and_camp()
	else:
		if _town_hall_ref != null and int(_town_hall_ref.get("stage")) >= 1:
			_build_resident_services_hall(onboarding, _town_hall_ref)
		else:
			_build_resident_services_tent(onboarding)
		_build_airport_dock_and_seaplane()
	sync_bridges()
	_rebuild_building_footprint_cache()


func _build_tour_island_dock_and_camp() -> void:
	## Mystery Island Tour landmarks ONLY: rustic landing pier + Twin-Pontoon Seaplane + traveler campfire & DIY stump!
	## Strictly excludes Home Island Resident Services Hall/Tent and Home Airport Gatehouse!
	var at := tile_map.get_airport_tile()
	var wp := tile_map.cell_center_world(at.x, at.y)
	var root := Node3D.new()
	root.name = "TourSeaplaneDock"
	root.position = Vector3(wp.x, wp.y, wp.z)
	_landmarks_root.add_child(root)

	# Wooden mooring bollards flanking the Mystery Island pier
	for bx in [-1.75, 1.75]:
		for bz in [0.2, 2.4]:
			var bol := _make_box_mesh(Vector3(0.24, 0.56, 0.24), Color(0.56, 0.40, 0.26))
			bol.position = Vector3(bx, 0.28, bz); root.add_child(bol)
			var cap := _make_box_mesh(Vector3(0.28, 0.08, 0.28), Color(0.84, 0.74, 0.54))
			cap.position = Vector3(bx, 0.58, bz); root.add_child(cap)

	# Twin-Pontoon Seaplane waiting at the pier
	var plane := Node3D.new()
	plane.name = "TourSeaplane"
	plane.position = Vector3(3.6, -0.14, 2.4)
	plane.rotation.y = -0.38
	root.add_child(plane)
	_seaplane_node = plane
	var fuse := _make_box_mesh(Vector3(1.24, 1.06, 3.10), Color(0.34, 0.62, 0.76))
	fuse.position = Vector3(0.0, 0.88, -0.10); plane.add_child(fuse)
	var nose := _make_box_mesh(Vector3(0.96, 0.82, 0.72), Color(0.94, 0.56, 0.38))
	nose.position = Vector3(0.0, 0.84, 1.72); plane.add_child(nose)
	var cabin_glass := _make_box_mesh(Vector3(1.12, 0.44, 0.86), Color(0.76, 0.90, 0.96), true)
	cabin_glass.position = Vector3(0.0, 1.24, 0.98); plane.add_child(cabin_glass)
	var stripe := _make_box_mesh(Vector3(1.30, 0.22, 3.16), Color(0.95, 0.91, 0.80))
	stripe.position = Vector3(0.0, 0.78, -0.10); plane.add_child(stripe)
	var wing := _make_box_mesh(Vector3(4.80, 0.16, 1.18), Color(0.94, 0.56, 0.38))
	wing.position = Vector3(0.0, 1.46, 0.20); plane.add_child(wing)
	var tail := _make_box_mesh(Vector3(0.18, 0.92, 0.86), Color(0.94, 0.56, 0.38))
	tail.position = Vector3(0.0, 1.42, -1.42); plane.add_child(tail)
	for px_f in [-0.88, 0.88]:
		var flt := _make_box_mesh(Vector3(0.38, 0.32, 3.05), Color(0.90, 0.86, 0.76))
		flt.position = Vector3(px_f, 0.14, 0.15); plane.add_child(flt)

	# Cozy Traveler Campfire & Field DIY Stump on the Mystery Island clearing!
	var po := tile_map.get_plaza_origin()
	var cp := tile_map.cell_center_world(po.x + 2, po.y + 2)
	var camp := Node3D.new()
	camp.name = "TourTravelerCamp"
	camp.position = Vector3(cp.x, cp.y, cp.z)
	_landmarks_root.add_child(camp)
	_add_catalog_piece(camp, "prop_campfire_warm", Vector3.ZERO, 0.0, Vector3.ONE * 0.96)
	_add_catalog_piece(camp, "in_potting_bench", Vector3(2.2, 0.0, -0.4), -16.0, Vector3.ONE * 0.82)
	_campfire_flame = Node3D.new()
	camp.add_child(_campfire_flame)
	var fl_o := _make_box_mesh(Vector3(0.30, 0.42, 0.30), Color(0.95, 0.52, 0.24), true)
	fl_o.position = Vector3(0.0, 0.40, 0.0); _campfire_flame.add_child(fl_o)
	var fl_i := _make_box_mesh(Vector3(0.16, 0.28, 0.16), Color(0.98, 0.84, 0.42), true)
	fl_i.position = Vector3(0.0, 0.44, 0.0); _campfire_flame.add_child(fl_i)
	_campfire_light = OmniLight3D.new()
	_campfire_light.position = Vector3(0.0, 0.90, 0.0)
	_campfire_light.light_color = Color("#FFAA4A"); _campfire_light.light_energy = 0.65
	_campfire_light.omni_range = 4.6; _campfire_light.omni_attenuation = 1.65
	camp.add_child(_campfire_light)


func refresh_island_flag(town_hall: Variant) -> void:
	if town_hall != null:
		_town_hall_ref = town_hall
	if _island_flag_mi == null or not is_instance_valid(_island_flag_mi) or _town_hall_ref == null:
		return
	if _town_hall_ref.has_method("build_flag_image"):
		var img: Image = _town_hall_ref.call("build_flag_image") as Image
		if img != null:
			var tex := ImageTexture.create_from_image(img)
			var mat := StandardMaterial3D.new()
			mat.albedo_texture = tex
			mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
			mat.cull_mode = BaseMaterial3D.CULL_DISABLED
			mat.roughness = 0.85
			_island_flag_mi.material_override = mat


func _add_catalog_piece(parent: Node3D, bid: String, pos: Vector3, rot_y_deg: float = 0.0, scale_v: Vector3 = Vector3.ONE, variant: String = "default") -> Node3D:
	var inst := _instantiate_catalog_block(bid, variant)
	if inst == null:
		return null
	inst.position = pos
	inst.rotation_degrees.y = rot_y_deg
	inst.scale = scale_v
	parent.add_child(inst)
	return inst


func _build_tent_pavilion(parent: Node3D, scale_f: float, variant: String = "default") -> void:
	## Reuses handcrafted palette-ramped `prop_camp_tent` GLB at >= 1.24x scale (doorway >= 2.45m tall!)
	if _add_catalog_piece(parent, "prop_camp_tent", Vector3.ZERO, 0.0, Vector3.ONE * scale_f, variant) != null:
		return
	# Headless-safe fallback A-frame matching the real doorway proportions (>= 2.5m tall)
	var hw := 2.2 * scale_f
	var hd := 1.8 * scale_f
	var body := _make_box_mesh(Vector3(hw * 2.0, 2.8 * scale_f, hd * 2.0), Color("#F2E8D6"))
	body.position = Vector3(0.0, 1.4 * scale_f, 0.0)
	parent.add_child(body)


func _build_resident_services_tent(onboarding: IsleOnboardingScript) -> void:
	var po := tile_map.get_plaza_origin()
	var center_x := (float(po.x) + 3.0) * IsleTileMapScript.TILE_SIZE_M + IsleTileMapScript.ORIGIN_X
	var north_z := (float(po.y) + 1.0) * IsleTileMapScript.TILE_SIZE_M + IsleTileMapScript.ORIGIN_Z
	var base_y := tile_map.world_surface_y(center_x, north_z)

	var root := Node3D.new()
	root.name = "ResidentServicesTent"
	root.position = Vector3(center_x, base_y, north_z)
	_landmarks_root.add_child(root)

	# Spacious palette-ramped Resident Services Pavilion (1.36x so doorway clears 2.875m residents!)
	_build_tent_pavilion(root, 1.36, "default")

	# Stone perimeter curbing edging the brick Plaza so brick never slices sharply into winter snow!
	for kx in [-4.0, 0.0, 4.0]:
		_add_catalog_piece(root, "stone_curb_4m", Vector3(kx, -0.35, -3.45), 0.0, Vector3(0.95, 0.55, 0.16), "default")
	for kz in [-1.0, 3.0]:
		_add_catalog_piece(root, "stone_curb_4m", Vector3(-6.15, -0.35, kz), 90.0, Vector3(0.95, 0.55, 0.16), "default")
		_add_catalog_piece(root, "stone_curb_4m", Vector3(6.15, -0.35, kz), 90.0, Vector3(0.95, 0.55, 0.16), "default")

	# Crafted MaiValley Plaza Props: wooden lamp posts, hydrangea bushes, sage garden bench, flowerpots!
	_add_catalog_piece(root, "lantern_pole_wood", Vector3(-4.85, 0.0, 2.35), 18.0, Vector3.ONE * 1.0)
	_add_catalog_piece(root, "lantern_pole_wood", Vector3(4.85, 0.0, 2.35), -162.0, Vector3.ONE * 1.0)
	_add_catalog_piece(root, "prop_garden_bench", Vector3(3.65, 0.0, 2.85), -14.0, Vector3.ONE * 0.94, "sage_bench")
	_add_catalog_piece(root, "env_bush_hydrangea", Vector3(-4.55, 0.0, -0.65), 14.0, Vector3.ONE * 1.0, "pink_hydrangea")
	_add_catalog_piece(root, "env_bush_hydrangea", Vector3(4.55, 0.0, -0.65), -20.0, Vector3.ONE * 1.0, "lavender_hydrangea")
	_add_catalog_piece(root, "prop_flowerpots", Vector3(2.95, 0.0, 1.85), -12.0, Vector3.ONE * 0.96)

	# Outdoor DIY workbench potting bench on right side of Resident Services pavilion!
	if _add_catalog_piece(root, "in_potting_bench", Vector3(3.35, 0.0, 0.55), -18.0, Vector3.ONE * 0.84) == null:
		var stump := _make_box_mesh(Vector3(0.76, 0.62, 0.76), Color(0.56, 0.39, 0.25))
		stump.position = Vector3(3.25, 0.31, 0.45); root.add_child(stump)

	# Crafted wooden island bulletin board w/ pitched shingle roof & pinned colorful notes
	for px_b in [-3.92, -2.88]:
		var post := _make_box_mesh(Vector3(0.14, 1.56, 0.14), Color(0.54, 0.38, 0.24))
		post.position = Vector3(px_b, 0.78, 0.72); root.add_child(post)
	var board_frame := _make_box_mesh(Vector3(1.26, 0.84, 0.12), Color(0.58, 0.40, 0.26))
	board_frame.position = Vector3(-3.40, 1.20, 0.72); root.add_child(board_frame)
	var board_cork := _make_box_mesh(Vector3(1.10, 0.68, 0.14), Color(0.86, 0.76, 0.58))
	board_cork.position = Vector3(-3.40, 1.20, 0.72); root.add_child(board_cork)
	var board_roof := _make_box_mesh(Vector3(1.42, 0.16, 0.48), Color(0.44, 0.64, 0.52))
	board_roof.position = Vector3(-3.40, 1.68, 0.72); root.add_child(board_roof)
	for note_d in [[Vector3(-3.66, 1.26, 0.80), Color(0.96, 0.88, 0.54)], [Vector3(-3.24, 1.16, 0.80), Color(0.94, 0.64, 0.52)]]:
		var note := _make_box_mesh(Vector3(0.28, 0.24, 0.03), note_d[1] as Color)
		note.position = note_d[0] as Vector3; root.add_child(note)

	# Sculpted Millennium Nook Stop Terminal ATM kiosk
	var atm_base := _make_box_mesh(Vector3(0.92, 0.16, 0.78), Color(0.54, 0.50, 0.44))
	atm_base.position = Vector3(-3.25, 0.08, -0.58); root.add_child(atm_base)
	var atm_body := _make_box_mesh(Vector3(0.82, 1.54, 0.66), Color(0.89, 0.85, 0.76))
	atm_body.position = Vector3(-3.25, 0.92, -0.58); root.add_child(atm_body)
	var atm_bezel := _make_box_mesh(Vector3(0.66, 0.54, 0.10), Color(0.35, 0.33, 0.29))
	atm_bezel.position = Vector3(-3.25, 1.28, -0.26); root.add_child(atm_bezel)
	var atm_scr := _make_box_mesh(Vector3(0.56, 0.42, 0.12), Color(0.42, 0.82, 0.62), true)
	atm_scr.position = Vector3(-3.25, 1.28, -0.24); root.add_child(atm_scr)
	var atm_key := _make_box_mesh(Vector3(0.58, 0.14, 0.22), Color(0.94, 0.91, 0.84))
	atm_key.position = Vector3(-3.25, 0.86, -0.22); atm_key.rotation.x = 0.35; root.add_child(atm_key)
	var atm_canopy := _make_box_mesh(Vector3(0.90, 0.16, 0.78), Color(0.38, 0.66, 0.50))
	atm_canopy.position = Vector3(-3.25, 1.74, -0.56); root.add_child(atm_canopy)

	# Warm Plaza Campfire south of the pavilion using handcrafted prop_campfire_warm!
	var fire_root := Node3D.new()
	fire_root.name = "PlazaCampfire"
	fire_root.position = Vector3(0.0, 0.0, 4.1)
	root.add_child(fire_root)
	if _add_catalog_piece(fire_root, "prop_campfire_warm", Vector3.ZERO, 0.0, Vector3.ONE * 0.96) == null:
		for i in range(8):
			var ang := float(i) * TAU / 8.0
			var stone := _make_box_mesh(Vector3(0.28, 0.20, 0.24), Color(0.58, 0.56, 0.52))
			stone.position = Vector3(cos(ang) * 0.58, 0.10, sin(ang) * 0.58)
			fire_root.add_child(stone)

	var lit := (onboarding == null or onboarding.phase in [IsleOnboardingScript.PHASE_NAMING_CEREMONY, IsleOnboardingScript.PHASE_DAY1_SLEEP, IsleOnboardingScript.PHASE_ACTIVE])
	_campfire_flame = Node3D.new()
	_campfire_flame.visible = lit
	fire_root.add_child(_campfire_flame)
	var fl_outer := _make_box_mesh(Vector3(0.32, 0.46, 0.32), Color(0.95, 0.52, 0.24), true)
	fl_outer.position = Vector3(0.0, 0.42, 0.0); _campfire_flame.add_child(fl_outer)
	var fl_inner := _make_box_mesh(Vector3(0.18, 0.32, 0.18), Color(0.98, 0.84, 0.42), true)
	fl_inner.position = Vector3(0.0, 0.46, 0.0); _campfire_flame.add_child(fl_inner)

	_campfire_light = OmniLight3D.new()
	_campfire_light.position = Vector3(0.0, 0.95, 0.0)
	_campfire_light.light_color = Color("#FFAA4A")
	_campfire_light.light_energy = 0.72 if lit else 0.0
	_campfire_light.omni_range = 5.2
	_campfire_light.omni_attenuation = 1.65
	fire_root.add_child(_campfire_light)


func _build_resident_services_hall(onboarding: IsleOnboardingScript, town_hall: Variant) -> void:
	## Carbon's Upgraded Resident Services Hall (red_brick_guild + roof_moss_green + clock tower + swaying 16x16 IslandFlagRig!)
	var po := tile_map.get_plaza_origin()
	var center_x := (float(po.x) + 3.0) * IsleTileMapScript.TILE_SIZE_M + IsleTileMapScript.ORIGIN_X
	var north_z := (float(po.y) + 1.0) * IsleTileMapScript.TILE_SIZE_M + IsleTileMapScript.ORIGIN_Z
	var base_y := tile_map.world_surface_y(center_x, north_z)

	var root := Node3D.new()
	root.name = "ResidentServicesHall"
	root.position = Vector3(center_x, base_y, north_z)
	_landmarks_root.add_child(root)

	if catalog != null:
		var hall_spec := {
			"id": "resident_services_hall",
			"pos": [0.0, 0.0, 0.0],
			"width_m": 7.4,
			"depth_m": 4.2,
			"floors": 1,
			"floor_height_m": 3.75,
			"plinth_height_m": 0.68,
			"roof_type": "gable_wide",
			"roof_height_m": 2.15,
			"wing_mode": "none",
			"recessed_porch": false,
			"theme": "red_brick_guild",
			"roof_ramp": "roof_moss_green",
		}
		root.add_child(OutdoorBuildingBuilder.build_building_node(hall_spec, catalog))
		var fz := OutdoorBuildingBuilder.compute_front_wall_local_z(hall_spec, 0)
		_add_catalog_piece(root, "door_double_glass_french", Vector3(0.0, 0.68, fz), 0.0, Vector3.ONE, "sage_conservatory")
		_add_catalog_piece(root, "stone_steps_2m", Vector3(0.0, 0.0, fz + 0.78), 0.0, Vector3(1.12, 0.72, 0.70))
		_add_catalog_piece(root, "awning_striped_cafe_3m", Vector3(0.0, 3.22, fz + 0.04), 0.0, Vector3(1.06, 1.0, 1.0), "ochre_stripe")

		# Palette-material Civic Clock Tower Dormer + Pendulum Clock + Weathervane Spire
		var clk_body := _make_palette_box(Vector3(1.36, 1.18, 0.85), "wall_cream")
		clk_body.position = Vector3(0.0, 5.05, 0.62); root.add_child(clk_body)
		var clk_trim := _make_palette_box(Vector3(1.48, 0.16, 0.96), "wood_dark")
		clk_trim.position = Vector3(0.0, 5.66, 0.62); root.add_child(clk_trim)
		_add_catalog_piece(root, "wall_clock_pendulum", Vector3(0.0, 5.08, 1.06), 0.0, Vector3.ONE * 1.05, "oak_light")
		_add_catalog_piece(root, "roof_weathervane_spire", Vector3(0.0, 6.52, 0.0), 0.0, Vector3.ONE * 1.12, "verdigris_teal")

		# Symmetric flowerbox windows, iron lanterns & gable tapestry banner
		_add_catalog_piece(root, "window_shutters_flowerbox", Vector3(-2.35, 2.34, fz), 0.0, Vector3.ONE * 0.96, "coral_shutter")
		_add_catalog_piece(root, "window_shutters_flowerbox", Vector3(2.35, 2.34, fz), 0.0, Vector3.ONE * 0.96, "coral_shutter")
		_add_catalog_piece(root, "lantern_wall_iron", Vector3(-1.58, 2.56, fz + 0.04), 0.0, Vector3.ONE)
		_add_catalog_piece(root, "lantern_wall_iron", Vector3(1.58, 2.56, fz + 0.04), 0.0, Vector3.ONE)
		_add_catalog_piece(root, "wall_banner_tapestry", Vector3(-3.74, 2.48, 0.0), -90.0, Vector3.ONE, "coral_gold")
		for lx_l in [-1.58, 1.58]:
			var lnt := OmniLight3D.new()
			lnt.position = Vector3(lx_l, 2.52, fz + 0.42)
			lnt.light_color = Color("#FFB252"); lnt.light_energy = 0.44; lnt.omni_range = 3.6; lnt.omni_attenuation = 1.85
			root.add_child(lnt)

	# Stone perimeter curbing edging the brick Plaza
	for kx in [-4.0, 0.0, 4.0]:
		_add_catalog_piece(root, "stone_curb_4m", Vector3(kx, -0.35, -3.45), 0.0, Vector3(0.95, 0.55, 0.16), "default")
	for kz in [-1.0, 3.0]:
		_add_catalog_piece(root, "stone_curb_4m", Vector3(-6.15, -0.35, kz), 90.0, Vector3(0.95, 0.55, 0.16), "default")
		_add_catalog_piece(root, "stone_curb_4m", Vector3(6.15, -0.35, kz), 90.0, Vector3(0.95, 0.55, 0.16), "default")

	# Live swaying 16x16 IslandFlagRig at right front plinth (4.25, 0, 2.65)
	var flag_root := Node3D.new()
	flag_root.name = "IslandFlagRig"
	flag_root.position = Vector3(4.25, 0.0, 2.65)
	root.add_child(flag_root)
	var f_base := _make_palette_box(Vector3(0.56, 0.32, 0.56), "stone_warm")
	f_base.position = Vector3(0.0, 0.16, 0.0); flag_root.add_child(f_base)
	var f_pole := _make_palette_box(Vector3(0.11, 4.35, 0.11), "wood_oak")
	f_pole.position = Vector3(0.0, 2.34, 0.0); flag_root.add_child(f_pole)
	var f_ball := _make_palette_box(Vector3(0.20, 0.20, 0.20), "brass_gold")
	f_ball.position = Vector3(0.0, 4.56, 0.0); flag_root.add_child(f_ball)
	var fpiv := Node3D.new()
	fpiv.name = "FlagPivot"
	fpiv.position = Vector3(0.06, 3.96, 0.0)
	flag_root.add_child(fpiv)
	var fmi := MeshInstance3D.new()
	var qm := QuadMesh.new()
	qm.size = Vector2(1.12, 0.76)
	fmi.mesh = qm
	fmi.position = Vector3(0.56, 0.0, 0.0)
	fpiv.add_child(fmi)
	_island_flag_pivot = fpiv
	_island_flag_mi = fmi
	refresh_island_flag(town_hall)

	# Shifted bulletin board (-4.65, 0, 1.45) to clear 7.4m civic facade + plaza lanterns & bench
	_add_catalog_piece(root, "lantern_pole_wood", Vector3(-5.15, 0.0, 2.65), 18.0, Vector3.ONE)
	_add_catalog_piece(root, "lantern_pole_wood", Vector3(5.15, 0.0, 2.65), -162.0, Vector3.ONE)
	_add_catalog_piece(root, "prop_garden_bench", Vector3(3.65, 0.0, 3.15), -14.0, Vector3.ONE * 0.94, "sage_bench")
	_add_catalog_piece(root, "in_potting_bench", Vector3(4.55, 0.0, 0.85), -18.0, Vector3.ONE * 0.84)
	for px_b in [-5.15, -4.15]:
		var post := _make_palette_box(Vector3(0.14, 1.56, 0.14), "wood_cedar")
		post.position = Vector3(px_b, 0.78, 1.45); root.add_child(post)
	var b_frame := _make_palette_box(Vector3(1.26, 0.84, 0.12), "wood_dark")
	b_frame.position = Vector3(-4.65, 1.20, 1.45); root.add_child(b_frame)
	var b_cork := _make_palette_box(Vector3(1.10, 0.68, 0.14), "wood_oak")
	b_cork.position = Vector3(-4.65, 1.20, 1.45); root.add_child(b_cork)
	var b_roof := _make_palette_box(Vector3(1.42, 0.16, 0.48), "roof_moss_green")
	b_roof.position = Vector3(-4.65, 1.68, 1.45); root.add_child(b_roof)

	# Plaza Campfire south of hall
	var fire_root := Node3D.new()
	fire_root.name = "PlazaCampfire"
	fire_root.position = Vector3(0.0, 0.0, 4.1)
	root.add_child(fire_root)
	_add_catalog_piece(fire_root, "prop_campfire_warm", Vector3.ZERO, 0.0, Vector3.ONE * 0.96)
	var lit := (onboarding == null or onboarding.phase in [IsleOnboardingScript.PHASE_NAMING_CEREMONY, IsleOnboardingScript.PHASE_DAY1_SLEEP, IsleOnboardingScript.PHASE_ACTIVE])
	_campfire_flame = Node3D.new()
	_campfire_flame.visible = lit
	fire_root.add_child(_campfire_flame)
	var fl_o := _make_box_mesh(Vector3(0.32, 0.46, 0.32), Color(0.95, 0.52, 0.24), true)
	fl_o.position = Vector3(0.0, 0.42, 0.0); _campfire_flame.add_child(fl_o)
	var fl_i := _make_box_mesh(Vector3(0.18, 0.32, 0.18), Color(0.98, 0.84, 0.42), true)
	fl_i.position = Vector3(0.0, 0.46, 0.0); _campfire_flame.add_child(fl_i)
	_campfire_light = OmniLight3D.new()
	_campfire_light.position = Vector3(0.0, 0.95, 0.0)
	_campfire_light.light_color = Color("#FFAA4A"); _campfire_light.light_energy = 0.72 if lit else 0.0
	_campfire_light.omni_range = 5.2; _campfire_light.omni_attenuation = 1.65
	fire_root.add_child(_campfire_light)


func _build_airport_dock_and_seaplane() -> void:
	var at := tile_map.get_airport_tile()
	var wp := tile_map.cell_center_world(at.x, at.y)
	var root := Node3D.new()
	root.name = "AirportSeaplaneDock"
	root.position = Vector3(wp.x, wp.y, wp.z)
	_landmarks_root.add_child(root)

	# Genuine MaiValley OutdoorBuildingBuilder Harbor Gatehouse (0.58m stone plinth + 1.0x French glass door!)
	var gh := Node3D.new()
	gh.position = Vector3(0.0, 0.0, -3.6)
	root.add_child(gh)
	if catalog != null:
		var gh_spec := {
			"id": "airport_gatehouse",
			"pos": [0.0, 0.0, 0.0],
			"width_m": 5.2,
			"depth_m": 3.4,
			"floors": 1,
			"floor_height_m": 3.50,
			"plinth_height_m": 0.58,
			"roof_type": "shed",
			"roof_height_m": 1.45,
			"theme": "harbor_navy_inn",
		}
		gh.add_child(OutdoorBuildingBuilder.build_building_node(gh_spec, catalog))
		var fz := OutdoorBuildingBuilder.compute_front_wall_local_z(gh_spec, 0)
		_add_catalog_piece(gh, "door_double_glass_french", Vector3(0.0, 0.58, fz), 0.0, Vector3.ONE, "navy_guild")
		_add_catalog_piece(gh, "porch_awning_2m", Vector3(0.0, 0.58, fz + 0.02), 0.0, Vector3(1.10, 1.0, 1.0), "slate_blue")
		_add_catalog_piece(gh, "stone_steps_2m", Vector3(0.0, 0.0, fz + 0.72), 0.0, Vector3(0.95, 0.65, 0.68))
		_add_catalog_piece(gh, "window_round_rose", Vector3(-1.72, 2.25, fz), 0.0, Vector3.ONE * 0.74, "slate_ring")
		_add_catalog_piece(gh, "window_round_rose", Vector3(1.72, 2.25, fz), 0.0, Vector3.ONE * 0.74, "slate_ring")
		_add_catalog_piece(gh, "lantern_pole_wood", Vector3(-2.85, 0.0, fz + 0.85), 0.0, Vector3.ONE)
		_add_catalog_piece(gh, "prop_flowerpots", Vector3(2.45, 0.0, fz + 0.78), -15.0, Vector3.ONE * 0.94)

	# Wooden mooring bollards flanking pier edges
	for bx in [-1.75, 1.75]:
		for bz in [0.2, 2.4]:
			var bol := _make_box_mesh(Vector3(0.24, 0.56, 0.24), Color(0.56, 0.40, 0.26))
			bol.position = Vector3(bx, 0.28, bz); root.add_child(bol)
			var cap := _make_box_mesh(Vector3(0.28, 0.08, 0.28), Color(0.84, 0.74, 0.54))
			cap.position = Vector3(bx, 0.58, bz); root.add_child(cap)

	# Procedural Twin-Pontoon Seaplane
	var plane := Node3D.new()
	plane.name = "MaiSeaplane"
	plane.position = Vector3(3.6, -0.14, 2.4)
	plane.rotation.y = -0.38
	root.add_child(plane)
	_seaplane_node = plane
	var fuse := _make_box_mesh(Vector3(1.24, 1.06, 3.10), Color(0.34, 0.62, 0.76))
	fuse.position = Vector3(0.0, 0.88, -0.10); plane.add_child(fuse)
	var nose := _make_box_mesh(Vector3(0.96, 0.82, 0.72), Color(0.94, 0.56, 0.38))
	nose.position = Vector3(0.0, 0.84, 1.72); plane.add_child(nose)
	var cabin_glass := _make_box_mesh(Vector3(1.12, 0.44, 0.86), Color(0.76, 0.90, 0.96), true)
	cabin_glass.position = Vector3(0.0, 1.24, 0.98); plane.add_child(cabin_glass)
	var stripe := _make_box_mesh(Vector3(1.30, 0.22, 3.16), Color(0.95, 0.91, 0.80))
	stripe.position = Vector3(0.0, 0.78, -0.10); plane.add_child(stripe)
	var wing := _make_box_mesh(Vector3(4.80, 0.16, 1.18), Color(0.94, 0.56, 0.38))
	wing.position = Vector3(0.0, 1.54, 0.12); plane.add_child(wing)
	var wing_tip_l := _make_box_mesh(Vector3(0.38, 0.22, 1.22), Color(0.95, 0.91, 0.80))
	wing_tip_l.position = Vector3(-2.35, 1.54, 0.12); plane.add_child(wing_tip_l)
	var wing_tip_r := _make_box_mesh(Vector3(0.38, 0.22, 1.22), Color(0.95, 0.91, 0.80))
	wing_tip_r.position = Vector3(2.35, 1.54, 0.12); plane.add_child(wing_tip_r)
	var tail_v := _make_box_mesh(Vector3(0.18, 0.98, 0.82), Color(0.94, 0.56, 0.38))
	tail_v.position = Vector3(0.0, 1.54, -1.52); plane.add_child(tail_v)
	var tail_h := _make_box_mesh(Vector3(1.85, 0.12, 0.56), Color(0.95, 0.91, 0.80))
	tail_h.position = Vector3(0.0, 1.22, -1.55); plane.add_child(tail_h)
	for sx in [-0.88, 0.88]:
		var flt := _make_box_mesh(Vector3(0.38, 0.28, 3.05), Color(0.93, 0.89, 0.80))
		flt.position = Vector3(sx, 0.16, 0.18); plane.add_child(flt)
		var flt_stripe := _make_box_mesh(Vector3(0.40, 0.08, 3.08), Color(0.34, 0.62, 0.76))
		flt_stripe.position = Vector3(sx, 0.26, 0.18); plane.add_child(flt_stripe)
		for sz_s in [-0.55, 0.65]:
			var strut := _make_box_mesh(Vector3(0.10, 0.68, 0.10), Color(0.44, 0.42, 0.38))
			strut.position = Vector3(sx * 0.78, 0.54, sz_s); strut.rotation.z = -0.35 * signf(sx)
			plane.add_child(strut)
	_seaplane_propeller = Node3D.new()
	_seaplane_propeller.position = Vector3(0.0, 0.84, 2.16)
	plane.add_child(_seaplane_propeller)
	var prop_hub := _make_box_mesh(Vector3(0.22, 0.22, 0.18), Color(0.42, 0.38, 0.34))
	_seaplane_propeller.add_child(prop_hub)
	var blade := _make_box_mesh(Vector3(1.18, 0.12, 0.06), Color(0.86, 0.78, 0.58))
	_seaplane_propeller.add_child(blade)


func _ensure_unique_npc_record(reg: ValleyCharacterRegistry, npc_id: String, display_name: String) -> Dictionary:
	## Synthesizes a 100% distinct original MaiValley OC via ValleyCharacterMaker so NO NPC
	## EVER clones the player's "clover" sprite! Registered in-memory (persist_to_user=false).
	if reg == null:
		return {}
	var cid := "isle_npc_%s" % npc_id
	var existing: Dictionary = reg.get_character_record(cid, false)
	if not existing.is_empty():
		return existing
	# Curated distinct look recipes for each original MaiValley island character!
	var recipe: Dictionary = CharacterMakerScript.new_recipe()
	match npc_id:
		"steward_mai": # 麦叔：温暖栗棕短发 + 圆框眼镜 + 学院毛衣 + 垂耳萌感
			recipe["hair"] = 0; recipe["bangs"] = 4; recipe["hair_color"] = 2; recipe["eyes"] = 2
			recipe["outfit"] = 2; recipe["fabric"] = 7; recipe["trim"] = 3; recipe["glasses"] = 1
			recipe["mouth"] = 1; recipe["skin"] = 3
		"twin_lizi": # 栗子：暖杏糖内扣短发 + 雏菊发夹 + 格纹围巾
			recipe["hair"] = 1; recipe["bangs"] = 1; recipe["hair_color"] = 3; recipe["eyes"] = 2
			recipe["outfit"] = 1; recipe["fabric"] = 3; recipe["trim"] = 4; recipe["clip"] = 1; recipe["clip_color"] = 3
			recipe["mouth"] = 1; recipe["skin"] = 2
		"twin_songguo": # 松果：雪松精灵短发 + 嫩芽发夹 + 海盐格纹围巾
			recipe["hair"] = 6; recipe["bangs"] = 7; recipe["hair_color"] = 1; recipe["eyes"] = 6
			recipe["outfit"] = 1; recipe["fabric"] = 6; recipe["trim"] = 7; recipe["clip"] = 3; recipe["clip_color"] = 7
			recipe["mouth"] = 4; recipe["skin"] = 2
		"starter_uchi": # 初始大姐头岛民：莓果双丸子蓬松卷发 + 猫耳 + 鲸尾暖裙（绝不再撞脸四叶！）
			recipe["hair"] = 2; recipe["bangs"] = 8; recipe["hair_color"] = 4; recipe["eyes"] = 5
			recipe["ears"] = 1; recipe["ear_color"] = 4; recipe["outfit"] = 3; recipe["fabric"] = 4; recipe["trim"] = 8
			recipe["mouth"] = 4; recipe["face"] = 2; recipe["skin"] = 1
		"starter_jock": # 初始元气岛民：薄荷层次狼尾 + 星星发夹 + 户外旅行外套
			recipe["hair"] = 9; recipe["bangs"] = 0; recipe["hair_color"] = 7; recipe["eyes"] = 3
			recipe["outfit"] = 0; recipe["fabric"] = 6; recipe["trim"] = 3; recipe["clip"] = 4; recipe["clip_color"] = 3
			recipe["mouth"] = 1; recipe["face"] = 1; recipe["skin"] = 4
		"curator_moyu": # 馆长墨羽：藤紫优雅齐肩直发 + 圆框学者镜 + 学院套装
			recipe["hair"] = 7; recipe["bangs"] = 4; recipe["hair_color"] = 5; recipe["eyes"] = 5
			recipe["glasses"] = 1; recipe["outfit"] = 2; recipe["fabric"] = 1; recipe["trim"] = 2
			recipe["mouth"] = 2; recipe["skin"] = 1
		"secretary_kui": # 小葵：暖蜜金高马尾 + 向日葵发夹 + 鹅黄学院开衫
			recipe["hair"] = 3; recipe["bangs"] = 1; recipe["hair_color"] = 3; recipe["eyes"] = 1
			recipe["outfit"] = 2; recipe["fabric"] = 3; recipe["trim"] = 6; recipe["clip"] = 1; recipe["clip_color"] = 3
			recipe["mouth"] = 1; recipe["skin"] = 1
		"pilot_haiyan": # 海燕：海蓝清爽短发 + 飞行员圆镜 + 蔚蓝机长外套
			recipe["hair"] = 0; recipe["bangs"] = 5; recipe["hair_color"] = 6; recipe["eyes"] = 3
			recipe["outfit"] = 0; recipe["fabric"] = 1; recipe["trim"] = 4; recipe["glasses"] = 1
			recipe["mouth"] = 4; recipe["skin"] = 3
		"vil_maisui": # 麦穗：浅麦双麻花辫 + 蝴蝶结 + 奶油格纹裙
			recipe["hair"] = 4; recipe["bangs"] = 2; recipe["hair_color"] = 2; recipe["eyes"] = 0
			recipe["outfit"] = 3; recipe["fabric"] = 2; recipe["trim"] = 3; recipe["mouth"] = 1; recipe["skin"] = 1
		"vil_migan": # 蜜柑：柑橘微卷波波头 + 橙色花夹 + 珊瑚裙
			recipe["hair"] = 1; recipe["bangs"] = 6; recipe["hair_color"] = 3; recipe["eyes"] = 4
			recipe["outfit"] = 3; recipe["fabric"] = 4; recipe["trim"] = 3; recipe["clip"] = 1; recipe["clip_color"] = 4
			recipe["mouth"] = 4; recipe["skin"] = 2
		"vil_taiwan": # 苔丸：抹茶蓬松卷发 + 嫩芽发夹 + 苔绿毛衣
			recipe["hair"] = 6; recipe["bangs"] = 3; recipe["hair_color"] = 7; recipe["eyes"] = 2
			recipe["outfit"] = 1; recipe["fabric"] = 6; recipe["trim"] = 2; recipe["clip"] = 3; recipe["clip_color"] = 6
			recipe["mouth"] = 1; recipe["skin"] = 2
		"vil_zisu": # 紫苏：烟紫优雅长卷发 + 薰衣草洋裙
			recipe["hair"] = 8; recipe["bangs"] = 4; recipe["hair_color"] = 5; recipe["eyes"] = 5
			recipe["outfit"] = 3; recipe["fabric"] = 5; recipe["trim"] = 2; recipe["mouth"] = 2; recipe["skin"] = 1
		"vil_yansong": # 岩松：铁灰沉稳短发 + 粗织户外外套
			recipe["hair"] = 0; recipe["bangs"] = 0; recipe["hair_color"] = 8; recipe["eyes"] = 6
			recipe["outfit"] = 0; recipe["fabric"] = 7; recipe["trim"] = 1; recipe["mouth"] = 3; recipe["skin"] = 4
		"vil_hupo": # 琥珀：暖棕层次短发 + 圆框金镜 + 礼服马甲
			recipe["hair"] = 9; recipe["bangs"] = 5; recipe["hair_color"] = 1; recipe["eyes"] = 5
			recipe["outfit"] = 2; recipe["fabric"] = 4; recipe["trim"] = 3; recipe["glasses"] = 1
			recipe["mouth"] = 4; recipe["skin"] = 2
		"vil_baihua": # 白桦：霜白齐肩直发 + 青绿园艺围裙衫
			recipe["hair"] = 7; recipe["bangs"] = 2; recipe["hair_color"] = 0; recipe["eyes"] = 1
			recipe["outfit"] = 1; recipe["fabric"] = 6; recipe["trim"] = 8; recipe["mouth"] = 1; recipe["skin"] = 1
		"vil_shayu": # 砂羽：暖陶棕长发 + 砂金旅行斗篷
			recipe["hair"] = 5; recipe["bangs"] = 7; recipe["hair_color"] = 2; recipe["eyes"] = 3
			recipe["outfit"] = 0; recipe["fabric"] = 3; recipe["trim"] = 7; recipe["mouth"] = 4; recipe["skin"] = 3
		_:
			recipe = CharacterMakerScript.from_seed(absi(npc_id.hash()) + 104729)
			recipe["hat"] = 0 # Keep player's beret signature silhouette unique!
	var maker := CharacterMakerScript.new()
	var gen := maker.generate(recipe, cid, display_name)
	if not gen.is_empty():
		var reg_res := reg.register_custom_from_images(gen["spec"] as Dictionary, gen["images"] as Dictionary, false, true, true)
		if bool(reg_res.get("ok", false)):
			return reg.get_character_record(cid, false)
	return reg.get_character_record("marina", true)


func sync_npcs(onboarding: IsleOnboardingScript, museum: Variant = null, villagers: Variant = null, town_hall: Variant = null, tour_recruit_vid: String = "", is_tour_island: bool = false) -> void:
	if tile_map == null or db == null:
		return
	if villagers != null:
		_villagers_ref = villagers
	if town_hall != null:
		_town_hall_ref = town_hall
	var po := tile_map.get_plaza_origin()
	var at := tile_map.get_airport_tile()
	var layout_spots: Dictionary = {}
	if is_tour_island or not tour_recruit_vid.is_empty():
		# Mystery Island mode: ONLY show the pilot on the left dock edge + optional recruitable villager by campfire!
		layout_spots["pilot_haiyan"] = Vector2i(at.x - 2, at.y - 1)
		if not tour_recruit_vid.is_empty():
			layout_spots[tour_recruit_vid] = Vector2i(po.x + 4, po.y + 3)
	else:
		layout_spots = {
			"steward_mai": Vector2i(po.x + 2, po.y + 3),
			"twin_lizi": Vector2i(po.x + 0, po.y + 3),
			"twin_songguo": Vector2i(po.x + 6, po.y + 3),
			"pilot_haiyan": Vector2i(at.x + 1, at.y - 1),
		}
		if _town_hall_ref != null and int(_town_hall_ref.get("stage")) >= 1:
			layout_spots["secretary_kui"] = Vector2i(po.x + 4, po.y + 3)
		if _villagers_ref != null:
			var ros: Dictionary = _villagers_ref.get("roster") as Dictionary
			for vid_k in ros.keys():
				var vid := String(vid_k)
				var vr := ros[vid] as Dictionary
				var hc: Array = vr.get("house_cell", [-1, -1]) as Array
				var stand_c := Vector2i(po.x + 1, po.y + 5)
				if hc.size() == 2 and int(hc[0]) >= 0:
					stand_c = Vector2i(int(hc[0]) + 1, int(hc[1]) + 4)
					if not tile_map.get_placement_at(stand_c.x, stand_c.y).is_empty():
						for alt_dx in [0, 2, -1, 3]:
							var ac := Vector2i(int(hc[0]) + alt_dx, int(hc[1]) + 4)
							if tile_map.in_bounds(ac.x, ac.y) and tile_map.get_walkable_land(ac.x, ac.y):
								stand_c = ac
								break
				layout_spots[vid] = stand_c
			# Campsite visitor standing warmly outside the campsite tent!
			var cs_d: Dictionary = _villagers_ref.get("campsite") as Dictionary
			var c_vis := String(cs_d.get("visitor_id", ""))
			if not c_vis.is_empty() and int(cs_d.get("cx", -1)) >= 0:
				layout_spots[c_vis] = Vector2i(int(cs_d["cx"]) + 2, int(cs_d["cz"]) + 4)
		else:
			layout_spots["starter_uchi"] = Vector2i(po.x + 0, po.y + 5)
			layout_spots["starter_jock"] = Vector2i(po.x + 6, po.y + 5)
			if onboarding != null and onboarding.phase != IsleOnboardingScript.PHASE_LANDED_DOCK:
				for sid in ["starter_uchi", "starter_jock"]:
					if onboarding.villager_tent_cells.has(sid):
						var tc: Vector2i = onboarding.villager_tent_cells[sid] as Vector2i
						layout_spots[sid] = Vector2i(tc.x + 1, tc.y + 4)
		if museum != null and String(museum.get("stage")) != "none":
			var mc: Vector2i = museum.get("tent_cell") as Vector2i
			if mc.x >= 0:
				layout_spots["curator_moyu"] = Vector2i(mc.x + 2, mc.y + 3)

	var reg: ValleyCharacterRegistry = ValleyCharacterRegistry.get_shared(catalog)
	# Remove stale NPCs not in layout_spots (e.g. switching into/out of Mystery Island!)
	var stale_npcs: Array = []
	for old_id in _npc_actors.keys():
		if not layout_spots.has(old_id):
			stale_npcs.append(old_id)
	for sid_old in stale_npcs:
		var a_old: ValleyResidentActor = _npc_actors[sid_old] as ValleyResidentActor
		if a_old != null and is_instance_valid(a_old):
			a_old.queue_free()
		_npc_actors.erase(sid_old)

	for nid in layout_spots.keys():
		var cell: Vector2i = layout_spots[nid] as Vector2i
		var wp := tile_map.cell_center_world(cell.x, cell.y)
		if _npc_actors.has(nid) and is_instance_valid(_npc_actors[nid]):
			var existing: ValleyResidentActor = _npc_actors[nid] as ValleyResidentActor
			if is_tour_island or not tour_recruit_vid.is_empty() or nid in ["pilot_haiyan", "steward_mai", "twin_lizi", "twin_songguo", "secretary_kui", "curator_moyu"]:
				existing.current_anchor_pos = wp
				existing.position = wp
			continue
		var actor := ValleyResidentActor.new()
		actor.name = "Npc_%s" % nid
		_npcs_root.add_child(actor)
		var disp := db.get_npc_name(String(nid))
		var rec: Dictionary = _ensure_unique_npc_record(reg, String(nid), disp)
		if not rec.is_empty():
			actor.setup_resident_from_record(rec, wp, {}, _last_cam_pitch, _last_cam_yaw, false)
		else:
			actor.setup_resident("res://assets/characters/marina_front.png", wp, {}, _last_cam_pitch, _last_cam_yaw, reg)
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
	_mailbox_flag_pivot = null
	for ak in _acre_flora_nodes.keys():
		var fn: Node3D = _acre_flora_nodes[ak] as Node3D
		if fn != null and is_instance_valid(fn):
			fn.queue_free()
	_acre_flora_nodes.clear()
	for bk in _bridge_nodes.keys():
		var bn: Node3D = _bridge_nodes[bk] as Node3D
		if bn != null and is_instance_valid(bn):
			bn.queue_free()
	_bridge_nodes.clear()
	_shake_anims.clear()
	_last_center_acre = Vector2i(-99, -99)


func sync_bridges() -> void:
	## Spawns Carbon's 5 full palette-material 3D walkable bridges over live flowing river water!
	if _bridges_root == null or tile_map == null:
		return
	var wanted: Dictionary = {}
	for bid_k in tile_map.bridges.keys():
		var b := tile_map.bridges[bid_k] as Dictionary
		var bid := String(bid_k)
		var sig := "%s|%d|%d|%s|%d" % [String(b.get("style", "log_bridge")), int(b.get("cx", 0)), int(b.get("cz", 0)), String(b.get("dir", "east")), int(b.get("span", 3))]
		wanted[bid] = true
		var need := (not _bridge_nodes.has(bid)) or (not is_instance_valid(_bridge_nodes[bid]))
		if not need and String((_bridge_nodes[bid] as Node3D).get_meta("bsig", "")) != sig:
			(_bridge_nodes[bid] as Node3D).queue_free()
			_bridge_nodes.erase(bid)
			need = true
		if need:
			var bn := _build_3d_bridge_node(b)
			bn.name = "Bridge_%s" % bid
			bn.set_meta("bsig", sig)
			_bridges_root.add_child(bn)
			_bridge_nodes[bid] = bn
	var stale: Array = []
	for old_b in _bridge_nodes.keys():
		if not wanted.has(old_b):
			stale.append(old_b)
	for sb in stale:
		if is_instance_valid(_bridge_nodes[sb]):
			(_bridge_nodes[sb] as Node3D).queue_free()
		_bridge_nodes.erase(sb)


func _build_3d_bridge_node(b: Dictionary) -> Node3D:
	var style := String(b.get("style", "log_bridge"))
	var cx := int(b.get("cx", 0))
	var cz := int(b.get("cz", 0))
	var dir := String(b.get("dir", "east"))
	var span := clampi(int(b.get("span", 3)), 2, 5)
	var cs := IsleTileMapScript.TILE_SIZE_M
	var is_ew := (dir == "east" or dir == "west")
	var span_m := float(span) * cs
	var width_m := 2.0 * cs # 4.0m wide!
	var dx := 1 if is_ew else 0
	var dz := 0 if is_ew else 1
	var lv := maxi(1, tile_map.get_height(cx - dx, cz - dz))
	var base_y := IsleTileMapScript.tier_y(lv)

	var root := Node3D.new()
	var mid_x := IsleTileMapScript.ORIGIN_X + (float(cx) + (float(span) * 0.5 if is_ew else 1.0)) * cs
	var mid_z := IsleTileMapScript.ORIGIN_Z + (float(cz) + (1.0 if is_ew else float(span) * 0.5)) * cs
	root.position = Vector3(mid_x, base_y, mid_z)
	if not is_ew:
		root.rotation_degrees.y = -90.0 # Local +X = along span, Local Z = across width (±2.0m)!

	# Side-rail physical colliders (Layer 1) so walking across never slips into river while ends remain 100% open!
	var rail_body := StaticBody3D.new()
	rail_body.collision_layer = 1
	rail_body.collision_mask = 0
	for rz in [-width_m * 0.5 + 0.08, width_m * 0.5 - 0.08]:
		var sh := CollisionShape3D.new()
		var bx := BoxShape3D.new()
		bx.size = Vector3(span_m, 0.70, 0.16)
		sh.shape = bx
		sh.position = Vector3(0.0, 0.42, rz)
		rail_body.add_child(sh)
	root.add_child(rail_body)

	# 1. Deck + Abutments + Style-Specific Arches/Cables/Lanterns (100% toon_palette.gdshader!)
	var half_s := span_m * 0.5
	var hw := width_m * 0.5
	if style == "wooden_plank_bridge" and span == 2 and catalog != null and catalog.has_block("wood_bridge_3m"):
		_add_catalog_piece(root, "wood_bridge_3m", Vector3(0.0, 0.0, 0.0), 0.0, Vector3(span_m / 4.38, 0.92, width_m / 2.63))
		return root

	if style == "log_bridge":
		var n_logs := int(roundf(span_m / 0.34))
		for i in range(n_logs):
			var lx := -half_s + (float(i) + 0.5) * (span_m / float(n_logs))
			var arch_y := 0.14 + sin((float(i) + 0.5) / float(n_logs) * PI) * 0.08
			var plank := _make_palette_box(Vector3(0.30, 0.16, width_m - 0.16), "wood_cedar" if i % 2 == 0 else "wood_oak")
			plank.position = Vector3(lx, arch_y - 0.06, 0.0); root.add_child(plank)
		for sz_r in [-hw + 0.12, hw - 0.12]:
			var beam := _make_palette_box(Vector3(span_m + 0.45, 0.22, 0.24), "wood_dark")
			beam.position = Vector3(0.0, 0.08, sz_r); root.add_child(beam)
			var rail := _make_palette_box(Vector3(span_m + 0.2, 0.11, 0.12), "wood_cedar")
			rail.position = Vector3(0.0, 0.64, sz_r); root.add_child(rail)
			for p_i in range(span + 1):
				var px_p := -half_s + float(p_i) * cs
				var post := _make_palette_box(Vector3(0.18, 0.68, 0.18), "wood_dark")
				post.position = Vector3(px_p, 0.34, sz_r); root.add_child(post)
		for ex in [-half_s - 0.16, half_s + 0.16]:
			var abut := _make_palette_box(Vector3(0.42, 0.54, width_m + 0.16), "stone_field")
			abut.position = Vector3(ex, -0.14, 0.0); root.add_child(abut)
	elif style == "suspension_bridge":
		var n_pl := int(roundf(span_m / 0.38))
		for i in range(n_pl):
			var lx := -half_s + (float(i) + 0.5) * (span_m / float(n_pl))
			var sag := 0.14 - sin((float(i) + 0.5) / float(n_pl) * PI) * 0.05
			var pl := _make_palette_box(Vector3(0.32, 0.12, width_m - 0.24), "wood_drift" if i % 2 == 0 else "wood_oak")
			pl.position = Vector3(lx, sag - 0.04, 0.0); root.add_child(pl)
		for sz_r in [-hw + 0.12, hw - 0.12]:
			for ex in [-half_s + 0.10, half_s - 0.10]:
				var pier := _make_palette_box(Vector3(0.38, 0.44, 0.38), "stone_warm")
				pier.position = Vector3(ex, 0.06, sz_r); root.add_child(pier)
				var tower := _make_palette_box(Vector3(0.22, 1.24, 0.22), "wood_dark")
				tower.position = Vector3(ex, 0.72, sz_r); root.add_child(tower)
				var band := _make_palette_box(Vector3(0.26, 0.08, 0.26), "iron_dark")
				band.position = Vector3(ex, 1.18, sz_r); root.add_child(band)
			var segs := 6
			for si in range(segs):
				var f0 := float(si) / float(segs)
				var f1 := float(si + 1) / float(segs)
				var fm := (f0 + f1) * 0.5
				var x_m := lerpf(-half_s + 0.10, half_s - 0.10, fm)
				var y_c := 1.24 - sin(fm * PI) * 0.52
				var cab := _make_palette_box(Vector3(span_m / float(segs) + 0.06, 0.08, 0.08), "fabric_ochre")
				cab.position = Vector3(x_m, y_c, sz_r); root.add_child(cab)
				var drop_h := maxf(0.20, y_c - 0.12)
				var rope := _make_palette_box(Vector3(0.05, drop_h, 0.05), "fabric_cream")
				rope.position = Vector3(x_m, 0.12 + drop_h * 0.5, sz_r); root.add_child(rope)
	elif style == "wooden_plank_bridge":
		var deck := _make_palette_box(Vector3(span_m + 0.3, 0.16, width_m - 0.12), "wood_oak")
		deck.position = Vector3(0.0, 0.08, 0.0); root.add_child(deck)
		for sz_r in [-hw + 0.12, hw - 0.12]:
			var rail := _make_palette_box(Vector3(span_m + 0.2, 0.12, 0.14), "wood_oak")
			rail.position = Vector3(0.0, 0.68, sz_r); root.add_child(rail)
			for p_i in range(span + 1):
				var px_p := -half_s + float(p_i) * cs
				var piling := _make_palette_box(Vector3(0.22, 1.32, 0.22), "wood_dark")
				piling.position = Vector3(px_p, 0.08, sz_r); root.add_child(piling)
				var cap := _make_palette_box(Vector3(0.26, 0.10, 0.26), "brass_gold")
				cap.position = Vector3(px_p, 0.78, sz_r); root.add_child(cap)
	elif style == "stone_bridge" or style == "brick_bridge":
		var is_brick := (style == "brick_bridge")
		var r_wall := "terracotta_pot" if is_brick else "stone_field"
		var r_deck := "roof_terracotta" if is_brick else "stone_warm"
		var r_cap := "stone_warm"
		var r_arch := "stone_warm" if is_brick else "stone_slate"
		var n_seg := span * 3
		for i in range(n_seg):
			var fm := (float(i) + 0.5) / float(n_seg)
			var lx := lerpf(-half_s, half_s, fm)
			var ay := 0.14 + sin(fm * PI) * 0.14
			var slab := _make_palette_box(Vector3(span_m / float(n_seg) + 0.04, 0.22, width_m - 0.10), r_deck)
			slab.position = Vector3(lx, ay - 0.08, 0.0); root.add_child(slab)
			for sz_r in [-hw + 0.14, hw - 0.14]:
				var para := _make_palette_box(Vector3(span_m / float(n_seg) + 0.04, 0.54, 0.26), r_wall)
				para.position = Vector3(lx, ay + 0.26, sz_r); root.add_child(para)
				var coping := _make_palette_box(Vector3(span_m / float(n_seg) + 0.05, 0.09, 0.32), r_cap)
				coping.position = Vector3(lx, ay + 0.56, sz_r); root.add_child(coping)
		# Underwater masonry piers reaching down to riverbed so arches never float!
		for ex in [-half_s + 0.25, half_s - 0.25]:
			var pier_w := _make_palette_box(Vector3(0.65, 1.15, width_m + 0.08), r_arch)
			pier_w.position = Vector3(ex, -0.45, 0.0); root.add_child(pier_w)
		# 4 Corner Newel Pillars w/ Stone Lanterns or Warm Brass Globes!
		for ex in [-half_s + 0.16, half_s - 0.16]:
			for sz_r in [-hw + 0.14, hw - 0.14]:
				var col_n := _make_palette_box(Vector3(0.38, 0.78, 0.38), r_wall)
				col_n.position = Vector3(ex, 0.42, sz_r); root.add_child(col_n)
				if is_brick:
					var globe := _make_palette_box(Vector3(0.24, 0.24, 0.24), "brass_gold")
					globe.position = Vector3(ex, 0.92, sz_r); root.add_child(globe)
				else:
					_add_catalog_piece(root, "prop_low_lantern_wood", Vector3(ex, 0.80, sz_r), 0.0, Vector3.ONE * 0.65, "stone_garden")
	return root


func _rebuild_building_footprint_cache() -> void:
	_building_footprints.clear()
	if tile_map == null:
		return
	var po := tile_map.get_plaza_origin()
	var pcx := (float(po.x) + 3.0) * IsleTileMapScript.TILE_SIZE_M + IsleTileMapScript.ORIGIN_X
	var pcz := (float(po.y) + 1.0) * IsleTileMapScript.TILE_SIZE_M + IsleTileMapScript.ORIGIN_Z
	var is_hall := (_town_hall_ref != null and int(_town_hall_ref.get("stage")) >= 1)
	_building_footprints.append(Vector4(pcx, pcz, 3.7 if is_hall else 2.8, 2.3 if is_hall else 2.4))
	for pv in tile_map.placements.values():
		var p := pv as Dictionary
		var k := String(p.get("kind", ""))
		if k in ["player_tent", "villager_tent", "villager_house", "player_house", "shop_t1", "museum_tent", "campsite"]:
			var cx := int(p.get("cx", 0))
			var cz := int(p.get("cz", 0))
			var w := maxi(1, int(p.get("w", 3)))
			var h := maxi(1, int(p.get("h", 3)))
			var wx := IsleTileMapScript.ORIGIN_X + (float(cx) + float(w) * 0.5) * IsleTileMapScript.TILE_SIZE_M
			var wz := IsleTileMapScript.ORIGIN_Z + (float(cz) + float(h) * 0.5) * IsleTileMapScript.TILE_SIZE_M
			_building_footprints.append(Vector4(wx, wz, float(w) * 0.95, float(h) * 0.85))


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
		var pk_now := String(p.get("kind", ""))
		var hs_now := int(p.get("house_stage", 0))
		var rc_now := String(p.get("roof_color", ""))
		var cs_vis := String((_villagers_ref.get("campsite") as Dictionary).get("visitor_id", "")) if (pk_now == "campsite" and _villagers_ref != null) else ""
		wanted[pid] = true
		var need_spawn := (not _prop_nodes.has(pid)) or (not is_instance_valid(_prop_nodes[pid]))
		if not need_spawn:
			var cur_n: Node3D = _prop_nodes[pid] as Node3D
			if String(cur_n.get_meta("prop_kind", "")) != pk_now or int(cur_n.get_meta("house_stage", 0)) != hs_now or String(cur_n.get_meta("roof_color", "")) != rc_now or String(cur_n.get_meta("cs_vis", "")) != cs_vis:
				cur_n.queue_free()
				_prop_nodes.erase(pid)
				need_spawn = true
		if need_spawn:
			var node := _spawn_prop_node(p)
			if node != null:
				node.set_meta("prop_kind", pk_now)
				node.set_meta("house_stage", hs_now)
				node.set_meta("roof_color", rc_now)
				node.set_meta("cs_vis", cs_vis)
				_props_root.add_child(node)
				_prop_nodes[pid] = node
		else:
			if pk_now == "fruit_tree" or (pk_now == "tree" and String(p.get("subtype", "")) == "fruit"):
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
	_sync_acre_ambient_flora(center_acre, radius)
	_rebuild_building_footprint_cache()


func _sync_acre_ambient_flora(center_acre: Vector2i, radius: int) -> void:
	## Deterministically scatters subtle MaiValley waterside reeds & wildflowers (NEVER on paths!).
	if tile_map == null or _flora_root == null or catalog == null:
		return
	var want_acres: Dictionary = {}
	for az in range(maxi(0, center_acre.y - radius), mini(IsleTileMapScript.ACRES_Z, center_acre.y + radius + 1)):
		for ax in range(maxi(0, center_acre.x - radius), mini(IsleTileMapScript.ACRES_X, center_acre.x + radius + 1)):
			var key := Vector2i(ax, az)
			want_acres[key] = true
			if _acre_flora_nodes.has(key) and is_instance_valid(_acre_flora_nodes[key]):
				continue
			var holder := Node3D.new()
			holder.name = "FloraAcre_%d_%d" % [ax, az]
			_flora_root.add_child(holder)
			var x0 := ax * IsleTileMapScript.ACRE_SIZE
			var z0 := az * IsleTileMapScript.ACRE_SIZE
			var placed := 0
			for cz in range(z0, mini(IsleTileMapScript.HEIGHT, z0 + IsleTileMapScript.ACRE_SIZE)):
				for cx in range(x0, mini(IsleTileMapScript.WIDTH, x0 + IsleTileMapScript.ACRE_SIZE)):
					if placed >= 14:
						break
					var h := absi((cx * 92821) ^ (cz * 68917) ^ 1337)
					if tile_map.get_ground(cx, cz) != IsleTileMapScript.Ground.GRASS:
						continue
					if tile_map.get_path(cx, cz) != IsleTileMapScript.PathKind.NONE:
						continue
					if tile_map.is_cell_blocked_by_placement(cx, cz):
						continue
					var near_water := false
					for d4 in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
						var ng := tile_map.get_ground(cx + d4.x, cz + d4.y)
						if ng == IsleTileMapScript.Ground.RIVER or ng == IsleTileMapScript.Ground.POND:
							near_water = true
							break
					if near_water and (h % 5 == 0):
						var wp := tile_map.cell_center_world(cx, cz)
						_add_catalog_piece(holder, "env_waterside_reeds", wp + Vector3(float((h % 7) - 3) * 0.14, 0.0, float(((h / 7) % 7) - 3) * 0.14), float(h % 360), Vector3.ONE * 0.96)
						placed += 1
					elif (h % 47 == 0):
						var wp2 := tile_map.cell_center_world(cx, cz)
						var fv := "default" if (h % 3 == 0) else ("lavender_field" if (h % 3 == 1) else "coral_poppies")
						_add_catalog_piece(holder, "env_wildflower_patch", wp2 + Vector3(float((h % 5) - 2) * 0.16, 0.0, float(((h / 5) % 5) - 2) * 0.16), float(h % 360), Vector3.ONE * 0.94, fv)
						placed += 1
			_acre_flora_nodes[key] = holder
	var stale: Array = []
	for ak in _acre_flora_nodes.keys():
		if not want_acres.has(ak):
			stale.append(ak)
	for ak in stale:
		var fn: Node3D = _acre_flora_nodes[ak] as Node3D
		if fn != null and is_instance_valid(fn):
			fn.queue_free()
		_acre_flora_nodes.erase(ak)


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
		var body := _make_box_mesh(Vector3(4.2, 2.8, 3.6), Color(0.95, 0.90, 0.72, 0.50), true)
		body.name = "Body"
		body.position = Vector3(0.0, 1.4, 0.0)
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
		_seaplane_node.position.y = -0.14 + sin(_time_acc * 1.9) * 0.055
		_seaplane_node.rotation.z = sin(_time_acc * 1.3) * 0.025
		if _seaplane_propeller != null and is_instance_valid(_seaplane_propeller):
			_seaplane_propeller.rotation.z += delta * 4.2
	if _campfire_flame != null and is_instance_valid(_campfire_flame) and _campfire_flame.visible:
		var s := 0.92 + sin(_time_acc * 9.5) * 0.12
		_campfire_flame.scale = Vector3(1.0, s, 1.0)
		if _campfire_light != null:
			_campfire_light.light_energy = 0.72 + sin(_time_acc * 7.2) * 0.10
	if _mailbox_flag_pivot != null and is_instance_valid(_mailbox_flag_pivot) and _mailbox_flag_raised:
		_mailbox_flag_pivot.rotation_degrees.z = -4.0 + sin(_time_acc * 3.8) * 5.0
	if _island_flag_pivot != null and is_instance_valid(_island_flag_pivot):
		_island_flag_pivot.rotation_degrees.y = sin(_time_acc * 2.6) * 6.5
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
	if not _drop_arcs.is_empty():
		var keep_a: Array[Dictionary] = []
		for arc in _drop_arcs:
			var nd: Node3D = arc["node"] as Node3D
			var t := float(arc["t"]) + delta
			var dur := float(arc["dur"])
			if t >= dur or nd == null or not is_instance_valid(nd):
				if nd != null and is_instance_valid(nd):
					nd.queue_free()
			else:
				var f := t / dur
				var p0 := arc["start"] as Vector3
				var p1 := arc["end"] as Vector3
				var pos := p0.lerp(p1, f)
				pos.y += sin(f * PI) * 1.15
				nd.position = pos
				nd.rotation.y += delta * 5.2
				arc["t"] = t
				keep_a.append(arc)
		_drop_arcs = keep_a
	if not _craft_puffs.is_empty():
		var keep_p: Array[Dictionary] = []
		for pf in _craft_puffs:
			var nd: Node3D = pf["node"] as Node3D
			var t := float(pf["t"]) + delta
			var dur := float(pf["dur"])
			if t >= dur or nd == null or not is_instance_valid(nd):
				if nd != null and is_instance_valid(nd):
					nd.queue_free()
			else:
				var f := t / dur
				nd.position += (pf["vel"] as Vector3) * delta
				nd.scale = Vector3.ONE * (1.0 + f * 0.75) * (1.0 - f * 0.65)
				pf["t"] = t
				keep_p.append(pf)
		_craft_puffs = keep_p


func _mount_mailbox_with_flag(parent: Node3D, pos: Vector3, rot_y: float) -> void:
	var mb_holder := Node3D.new()
	mb_holder.name = "PlayerMailboxRig"
	mb_holder.position = pos
	mb_holder.rotation_degrees.y = rot_y
	parent.add_child(mb_holder)
	if _add_catalog_piece(mb_holder, "prop_mailbox", Vector3.ZERO, 0.0, Vector3.ONE * 0.78) == null:
		var mp := _make_box_mesh(Vector3(0.14, 0.92, 0.14), Color(0.58, 0.40, 0.26))
		mp.position = Vector3(0.0, 0.46, 0.0); mb_holder.add_child(mp)
	# Animated Coral Red Flag mounted on right cheek of prop_mailbox (raises when unread/unclaimed mail arrives!)
	var piv := Node3D.new()
	piv.name = "MailboxFlagPivot"
	piv.position = Vector3(0.28, 1.24, 0.06)
	piv.rotation_degrees.z = -4.0 if _mailbox_flag_raised else 82.0
	mb_holder.add_child(piv)
	var stem := _make_box_mesh(Vector3(0.05, 0.34, 0.05), Color("#F4EDE0"))
	stem.position = Vector3(0.0, 0.17, 0.0); piv.add_child(stem)
	var pennant := _make_box_mesh(Vector3(0.22, 0.14, 0.04), Color("#E25A4E"), true)
	pennant.position = Vector3(0.11, 0.28, 0.0); piv.add_child(pennant)
	_mailbox_flag_pivot = piv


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
		var tvar := "coral_stripe" if (kind == "villager_tent" and String(p.get("npc_id", "")) == "starter_uchi") else "default"
		_build_tent_pavilion(root, 1.24, tvar)
		_add_catalog_piece(root, "prop_flowerpots", Vector3(2.25, 0.0, 1.85), -18.0, Vector3.ONE * 0.92)
		if kind == "player_tent":
			_mount_mailbox_with_flag(root, Vector3(-2.45, 0.0, 1.95), 14.0)
		return root

	if kind == "villager_house":
		# Carbon's 10-Theme Zero-Clone OutdoorBuildingBuilder Villager House (1.0x door, recessed_porch=false!)
		var sidx := int(p.get("house_style_idx", p.get("style_idx", 0)))
		var st := IsleVillagerHousesScript.get_exterior_style(sidx)
		if catalog != null:
			var v_spec := {
				"id": "villager_house_%s" % String(p.get("npc_id", sidx)),
				"pos": [0.0, 0.0, 0.0],
				"width_m": 5.0,
				"depth_m": 3.7,
				"floors": 1,
				"floor_height_m": 3.40,
				"plinth_height_m": 0.60,
				"roof_type": String(st.get("roof_type", "gable")),
				"roof_height_m": 1.85,
				"wing_mode": "none",
				"recessed_porch": false,
				"theme": String(st.get("theme", "timber_cream")),
				"roof_ramp": String(st.get("roof_ramp", "roof_terracotta")),
			}
			root.add_child(OutdoorBuildingBuilder.build_building_node(v_spec, catalog))
			var fz := OutdoorBuildingBuilder.compute_front_wall_local_z(v_spec, 0)
			_add_catalog_piece(root, String(st.get("door", "door_oak_entry")), Vector3(0.0, 0.60, fz), 0.0, Vector3.ONE, String(st.get("door_var", "default")))
			_add_catalog_piece(root, "stone_steps_2m", Vector3(0.0, 0.0, fz + 0.72), 0.0, Vector3(0.84, 0.64, 0.66))
			var awn := String(st.get("awning", ""))
			if not awn.is_empty():
				var awn_y := 3.05 if awn == "awning_striped_cafe_3m" else 0.60
				_add_catalog_piece(root, awn, Vector3(0.0, awn_y, fz + 0.03), 0.0, Vector3.ONE, String(st.get("awning_var", "default")))
			var win := String(st.get("window", "window_shutters_flowerbox"))
			var win_v := String(st.get("window_var", "default"))
			_add_catalog_piece(root, win, Vector3(-1.62, 2.20, fz), 0.0, Vector3.ONE * 0.88, win_v)
			_add_catalog_piece(root, win, Vector3(1.62, 2.20, fz), 0.0, Vector3.ONE * 0.88, win_v)
			var crown := String(st.get("crown", "chimney_stone"))
			if not crown.is_empty():
				_add_catalog_piece(root, crown, Vector3(-1.15 if crown == "chimney_stone" else 0.0, 5.45 if crown == "roof_weathervane_spire" else 4.95, -0.35), 0.0, Vector3.ONE * 0.96, String(st.get("crown_var", "default")))
			var yp := String(st.get("yard_prop", "prop_flowerpots"))
			if not yp.is_empty():
				_add_catalog_piece(root, yp, Vector3(2.15, 0.0, fz + 0.72), -18.0, Vector3.ONE * 0.90)
		return root

	if kind == "campsite":
		# Carbon's Dual-State Elevated CampsiteTimberDeck (empty sleeping bag vs visitor prop_camp_tent 1.24x!)
		for px_p in [-2.35, 0.0, 2.35]:
			for pz_p in [-1.95, 1.95]:
				var pile := _make_palette_box(Vector3(0.26, 0.52, 0.26), "wood_dark")
				pile.position = Vector3(px_p, 0.10, pz_p); root.add_child(pile)
		var trim_n := _make_palette_box(Vector3(5.32, 0.16, 4.52), "wood_dark")
		trim_n.position = Vector3(0.0, 0.26, 0.0); root.add_child(trim_n)
		for i in range(9):
			var pl_z := -1.96 + float(i) * 0.49
			var plank := _make_palette_box(Vector3(5.16, 0.08, 0.45), "wood_oak" if i % 2 == 0 else "wood_cedar")
			plank.position = Vector3(0.0, 0.34, pl_z); root.add_child(plank)
		var st1 := _make_palette_box(Vector3(2.10, 0.18, 0.34), "wood_oak")
		st1.position = Vector3(0.0, 0.18, 2.38); root.add_child(st1)
		var st2 := _make_palette_box(Vector3(2.10, 0.12, 0.34), "wood_cedar")
		st2.position = Vector3(0.0, 0.06, 2.70); root.add_child(st2)
		var rail_l := _make_palette_box(Vector3(0.14, 0.62, 1.85), "wood_dark")
		rail_l.position = Vector3(-2.52, 0.65, -1.25); root.add_child(rail_l)
		var rail_b := _make_palette_box(Vector3(1.95, 0.62, 0.14), "wood_dark")
		rail_b.position = Vector3(-1.55, 0.65, -2.14); root.add_child(rail_b)
		var has_camper := (_villagers_ref != null and not String((_villagers_ref.get("campsite") as Dictionary).get("visitor_id", "")).is_empty())
		if has_camper:
			_build_tent_pavilion(root, 1.24, "coral_stripe")
			var t_n := root.get_child(root.get_child_count() - 1) as Node3D
			if t_n != null: t_n.position = Vector3(0.0, 0.38, -0.12)
		else:
			var roll_bg := _make_palette_box(Vector3(1.15, 0.34, 0.52), "fabric_cream")
			roll_bg.position = Vector3(-1.15, 0.55, -0.85); root.add_child(roll_bg)
			var strap := _make_palette_box(Vector3(0.18, 0.38, 0.56), "fabric_ochre")
			strap.position = Vector3(-1.15, 0.55, -0.85); root.add_child(strap)
		_add_catalog_piece(root, "prop_campfire_warm", Vector3(1.95, 0.0, 2.55), 0.0, Vector3.ONE * 0.88)
		_add_catalog_piece(root, "prop_picnic_basket", Vector3(-1.90, 0.38, 1.42), 18.0, Vector3.ONE * 0.92)
		_add_catalog_piece(root, "lantern_pole_wood", Vector3(-2.85, 0.0, 2.15), 24.0, Vector3.ONE * 0.96)
		return root

	if kind == "housing_plot":
		# 3x3 roped reserved residential plot w/ carved timber sale sign
		for sx in [-2.6, 2.6]:
			for sz in [-2.6, 2.6]:
				var pk_p := _make_palette_box(Vector3(0.16, 0.72, 0.16), "wood_oak")
				pk_p.position = Vector3(sx, 0.36, sz); root.add_child(pk_p)
		for sz_r in [-2.6, 2.6]:
			var rp := _make_palette_box(Vector3(5.2, 0.06, 0.06), "fabric_ochre")
			rp.position = Vector3(0.0, 0.56, sz_r); root.add_child(rp)
		for sx_r in [-2.6, 2.6]:
			var rp2 := _make_palette_box(Vector3(0.06, 0.06, 5.2), "fabric_ochre")
			rp2.position = Vector3(sx_r, 0.56, 0.0); root.add_child(rp2)
		var sign_p := _make_palette_box(Vector3(0.14, 1.15, 0.14), "wood_cedar")
		sign_p.position = Vector3(-1.35, 0.58, 2.45); root.add_child(sign_p)
		var sign_b := _make_palette_box(Vector3(0.95, 0.58, 0.10), "wall_cream")
		sign_b.position = Vector3(-1.35, 1.02, 2.48); root.add_child(sign_b)
		return root

	if kind == "construction_site":
		if bool(p.get("reserve_marker", false)):
			return root
		# Original 「晴风木工募捐桩」 — 4 timber stakes + ochre rope + pitched cedar donation post w/ brass coin slot!
		for sx in [-0.72, 0.72]:
			for sz in [-0.72, 0.72]:
				var st_p := _make_palette_box(Vector3(0.12, 0.62, 0.12), "wood_oak")
				st_p.position = Vector3(sx, 0.31, sz); root.add_child(st_p)
		var rope_f := _make_palette_box(Vector3(1.48, 0.05, 0.05), "fabric_ochre")
		rope_f.position = Vector3(0.0, 0.48, 0.72); root.add_child(rope_f)
		var box_p := _make_palette_box(Vector3(0.54, 0.96, 0.44), "wood_cedar")
		box_p.position = Vector3(0.0, 0.48, 0.0); root.add_child(box_p)
		var roof_p := _make_palette_box(Vector3(0.68, 0.14, 0.58), "roof_moss_green")
		roof_p.position = Vector3(0.0, 1.02, 0.0); root.add_child(roof_p)
		var helm := _make_palette_box(Vector3(0.32, 0.16, 0.32), "fabric_ochre")
		helm.position = Vector3(0.0, 1.16, 0.0); root.add_child(helm)
		var slot_b := _make_palette_box(Vector3(0.26, 0.09, 0.08), "brass_gold")
		slot_b.position = Vector3(0.0, 0.72, 0.23); root.add_child(slot_b)
		return root

	if kind == "player_house":
		# Genuine MaiValley OutdoorBuildingBuilder Cottage/Mansion (0.64m stone plinth + 1.0x GLB doors/windows!)
		var hs := clampi(int(p.get("house_stage", 1)), 1, 7)
		var rc := String(p.get("roof_color", "terracotta"))
		var roof_ramp := "roof_terracotta"
		match rc:
			"moss", "moss_green": roof_ramp = "roof_moss_green"
			"slate", "slate_blue": roof_ramp = "roof_slate_blue"
			"lavender": roof_ramp = "roof_lavender"
		var b_theme := "timber_cream" if hs <= 2 else ("butter_bakery" if hs <= 4 else ("sage_clapboard" if hs == 5 else "blush_townhouse"))
		var b_w := 5.2 if hs <= 2 else (5.8 if hs <= 5 else 6.2)
		var b_d := 3.8 if hs <= 2 else 4.0
		var b_floors := 2 if hs >= 6 else 1
		var b_wing := "none" if hs <= 2 else ("left_l" if hs <= 4 else "right_l")
		var b_roof := "mansard" if hs >= 6 else "gable"
		if catalog != null:
			var h_spec := {
				"id": "player_house_s%d" % hs,
				"pos": [0.0, 0.0, 0.0],
				"width_m": b_w,
				"depth_m": b_d,
				"floors": b_floors,
				"floor_height_m": 3.45,
				"plinth_height_m": 0.64,
				"roof_type": b_roof,
				"roof_height_m": 1.95,
				"wing_mode": b_wing,
				"theme": b_theme,
				"roof_ramp": roof_ramp,
			}
			root.add_child(OutdoorBuildingBuilder.build_building_node(h_spec, catalog))
			var fz := OutdoorBuildingBuilder.compute_front_wall_local_z(h_spec, 0)
			# Strictly 1.0x scale door so lintel stands well above 2.875m residents!
			_add_catalog_piece(root, "door_oak_entry", Vector3(0.0, 0.64, fz), 0.0, Vector3.ONE, "teal_door" if hs >= 4 else "default")
			_add_catalog_piece(root, "porch_awning_2m", Vector3(0.0, 0.64, fz + 0.02), 0.0, Vector3.ONE, "moss_green" if hs >= 3 else "default")
			_add_catalog_piece(root, "stone_steps_2m", Vector3(0.0, 0.0, fz + 0.78), 0.0, Vector3(0.86, 0.68, 0.68))
			_add_catalog_piece(root, "window_shutters_flowerbox", Vector3(-1.68, 2.28, fz), 0.0, Vector3.ONE * 0.94, "blue_shutter")
			_add_catalog_piece(root, "window_shutters_flowerbox", Vector3(1.68, 2.28, fz), 0.0, Vector3.ONE * 0.94, "blue_shutter")
			_add_catalog_piece(root, "chimney_stone", Vector3(-1.55, 0.64 + float(b_floors) * 3.45 + 0.95, -0.55), 0.0, Vector3.ONE, "warm_brick")
			_add_catalog_piece(root, "lantern_wall_iron", Vector3(1.06, 2.48, fz + 0.04), 0.0, Vector3.ONE)
			_add_catalog_piece(root, "prop_flowerpots", Vector3(2.15, 0.0, fz + 0.62), -16.0, Vector3.ONE * 0.94)
			_add_catalog_piece(root, "env_bush_hydrangea", Vector3(-2.55, 0.0, fz - 0.15), 12.0, Vector3.ONE * 0.92, "pink_hydrangea")
			_mount_mailbox_with_flag(root, Vector3(-2.68, 0.0, fz + 0.85), 16.0)
			# Soft warm amber porch glow (never bleaches winter snowdrifts!)
			var hl := OmniLight3D.new()
			hl.position = Vector3(1.06, 2.42, fz + 0.45)
			hl.light_color = Color("#FFAD4E"); hl.light_energy = 0.42; hl.omni_range = 3.2; hl.omni_attenuation = 1.85
			root.add_child(hl)
		return root

	if kind == "shop_t1":
		# Genuine OutdoorBuildingBuilder General Store T1 (0.64m plinth + 1.0x French glass door + cafe awning!)
		if catalog != null:
			var s_spec := {
				"id": "shop_t1_bldg",
				"pos": [0.0, 0.0, 0.0],
				"width_m": 6.4,
				"depth_m": 4.2,
				"floors": 1,
				"floor_height_m": 3.55,
				"plinth_height_m": 0.64,
				"roof_type": "gable_wide",
				"roof_height_m": 2.05,
				"theme": "butter_bakery",
				"roof_ramp": "roof_moss_green",
			}
			root.add_child(OutdoorBuildingBuilder.build_building_node(s_spec, catalog))
			var fz := OutdoorBuildingBuilder.compute_front_wall_local_z(s_spec, 0)
			_add_catalog_piece(root, "roof_weathervane_spire", Vector3(0.0, 6.18, 0.0), 0.0, Vector3.ONE, "verdigris_teal")
			_add_catalog_piece(root, "door_double_glass_french", Vector3(-0.45, 0.64, fz), 0.0, Vector3.ONE, "sage_conservatory")
			_add_catalog_piece(root, "stone_steps_2m", Vector3(-0.45, 0.0, fz + 0.78), 0.0, Vector3(0.95, 0.68, 0.68))
			_add_catalog_piece(root, "awning_striped_cafe_3m", Vector3(0.0, 2.95, fz + 0.04), 0.0, Vector3(1.62, 1.0, 1.0), "teal_stripe")
			_add_catalog_piece(root, "window_bay_oriel", Vector3(1.98, 1.98, fz), 0.0, Vector3.ONE * 0.90, "moss_roof")
			_add_catalog_piece(root, "wall_shop_signboard", Vector3(3.26, 2.75, 0.95), 90.0, Vector3.ONE * 1.08, "tea_house")
			_add_catalog_piece(root, "lantern_pole_wood", Vector3(3.45, 0.0, fz + 0.85), -145.0, Vector3.ONE)
			_add_catalog_piece(root, "prop_bread_basket", Vector3(1.88, 0.0, fz + 0.95), -12.0, Vector3.ONE * 1.05)
			_add_catalog_piece(root, "prop_flowerpots", Vector3(-1.95, 0.0, fz + 0.85), 14.0, Vector3.ONE * 0.94)
			var sl := OmniLight3D.new()
			sl.position = Vector3(-0.35, 2.65, fz + 0.55)
			sl.light_color = Color("#FFB454"); sl.light_energy = 0.46; sl.omni_range = 3.5; sl.omni_attenuation = 1.80
			root.add_child(sl)
		# Sculpted teal timber 24h Drop-Off Box flanking left side of store
		var db_body := _make_box_mesh(Vector3(0.84, 0.96, 0.66), Color(0.36, 0.58, 0.68))
		db_body.position = Vector3(-2.95, 0.48, 2.65); root.add_child(db_body)
		var db_lid := _make_box_mesh(Vector3(0.92, 0.14, 0.74), Color(0.54, 0.40, 0.26))
		db_lid.position = Vector3(-2.95, 1.00, 2.65); db_lid.rotation.x = 0.12; root.add_child(db_lid)
		var db_slot := _make_box_mesh(Vector3(0.54, 0.10, 0.08), Color(0.92, 0.78, 0.44))
		db_slot.position = Vector3(-2.95, 0.76, 2.98); root.add_child(db_slot)
		return root

	if kind == "museum_tent":
		_build_tent_pavilion(root, 1.38, "default")
		_add_catalog_piece(root, "wall_banner_tapestry", Vector3(0.0, 2.45, 2.38), 0.0, Vector3.ONE * 0.86, "coral_gold")
		_add_catalog_piece(root, "lantern_pole_wood", Vector3(-3.25, 0.0, 2.35), 25.0, Vector3.ONE)
		_add_catalog_piece(root, "prop_flowerpots", Vector3(2.85, 0.0, 2.25), -20.0, Vector3.ONE * 0.94)
		return root

	if kind == "fossil_spot":
		var bar1 := _make_box_mesh(Vector3(0.82, 0.05, 0.14), Color(0.32, 0.24, 0.18))
		bar1.position = Vector3(0.0, 0.03, 0.0); bar1.rotation.y = 0.785
		root.add_child(bar1)
		var bar2 := _make_box_mesh(Vector3(0.82, 0.05, 0.14), Color(0.32, 0.24, 0.18))
		bar2.position = Vector3(0.0, 0.03, 0.0); bar2.rotation.y = -0.785
		root.add_child(bar2)
		return root

	if kind == "glow_spot" or kind == "glow_hole":
		var glow := _make_box_mesh(Vector3(0.68, 0.08, 0.68), Color(0.98, 0.86, 0.38), true)
		glow.position = Vector3(0.0, 0.05, 0.0)
		root.add_child(glow)
		var gl := OmniLight3D.new()
		gl.position = Vector3(0.0, 0.55, 0.0)
		gl.light_color = Color(1.0, 0.88, 0.44); gl.light_energy = 0.68; gl.omni_range = 2.8; gl.omni_attenuation = 1.7
		root.add_child(gl)
		return root

	if kind == "hole":
		var rim := _make_box_mesh(Vector3(0.92, 0.07, 0.92), Color(0.56, 0.44, 0.32))
		rim.position = Vector3(0.0, 0.03, 0.0); root.add_child(rim)
		var pit := _make_box_mesh(Vector3(0.66, 0.08, 0.66), Color(0.24, 0.18, 0.15))
		pit.position = Vector3(0.0, 0.04, 0.0); root.add_child(pit)
		return root

	if kind == "stump":
		var tr := _make_box_mesh(Vector3(0.76, 0.44, 0.76), Color(0.58, 0.40, 0.26))
		tr.position = Vector3(0.0, 0.22, 0.0); root.add_child(tr)
		var ring := _make_box_mesh(Vector3(0.64, 0.06, 0.64), Color(0.88, 0.76, 0.56))
		ring.position = Vector3(0.0, 0.45, 0.0); root.add_child(ring)
		return root

	if kind == "money_tree_sapling":
		var st := _make_box_mesh(Vector3(0.18, 0.85, 0.18), Color(0.64, 0.46, 0.28))
		st.position = Vector3(0.0, 0.42, 0.0); root.add_child(st)
		var lf := _make_box_mesh(Vector3(0.72, 0.52, 0.72), Color(0.54, 0.78, 0.44))
		lf.position = Vector3(0.0, 0.95, 0.0); root.add_child(lf)
		return root

	if kind == "money_tree":
		var inst_m := _instantiate_catalog_block("tree_oak_lowpoly")
		if inst_m != null:
			inst_m.scale = Vector3.ONE * 1.14
			root.add_child(inst_m)
		for off in [Vector3(-0.52, 2.55, 0.44), Vector3(0.52, 2.68, 0.40), Vector3(0.0, 3.05, 0.54)]:
			var bag := _make_box_mesh(Vector3(0.34, 0.36, 0.34), Color(0.95, 0.78, 0.30))
			bag.position = off; root.add_child(bag)
		return root

	if kind == "clam_spurt":
		var pin := _make_box_mesh(Vector3(0.24, 0.05, 0.24), Color(0.42, 0.36, 0.30))
		pin.position = Vector3(0.0, 0.025, 0.0); root.add_child(pin)
		var jet := _make_box_mesh(Vector3(0.12, 0.55, 0.12), Color(0.86, 0.94, 0.98, 0.82), true)
		jet.position = Vector3(0.0, 0.30, 0.0); root.add_child(jet)
		return root

	if kind == "message_bottle":
		var btl := _make_box_mesh(Vector3(0.26, 0.26, 0.62), Color(0.68, 0.86, 0.82, 0.85))
		btl.position = Vector3(0.0, 0.14, 0.0); btl.rotation.y = 0.5; root.add_child(btl)
		var scr := _make_box_mesh(Vector3(0.16, 0.16, 0.38), Color(0.94, 0.86, 0.66))
		scr.position = Vector3(0.0, 0.14, 0.0); scr.rotation.y = 0.5; root.add_child(scr)
		return root

	if kind == "fence":
		var model_f := IsleItemModelForgeScript.build_item_model(String(p.get("item_id", "fence_simple_wood")), db, catalog)
		root.add_child(model_f)
		return root

	if kind == "tree" or kind == "fruit_tree" or kind == "hardwood_tree" or kind == "cedar_tree":
		var is_f := (kind == "fruit_tree") or (String(p.get("subtype", "")) == "fruit")
		var is_c := (kind == "cedar_tree") or (String(p.get("subtype", "")) == "cedar")
		var seed_h := absi(cx * 73856093 ^ cz * 19349663)
		var bid := "tree_apple_lowpoly" if is_f else ("tree_pine_lowpoly" if is_c else ("tree_birch_lowpoly" if (seed_h % 3 == 0) else "tree_oak_lowpoly"))
		var tvar := "golden_pear" if (is_f and String(p.get("fruit_id", "")) == "fruit_pear") else "default"
		var inst := _instantiate_catalog_block(bid, tvar)
		var t_sc := 1.10 + float(seed_h % 12) * 0.01 # Cozy sheltering height (4.8m..6.0m) — never bonsai!
		if inst != null:
			inst.rotation_degrees.y = float(seed_h % 40) - 20.0
			inst.scale = Vector3.ONE * t_sc
			root.add_child(inst)
		if is_f:
			var fc := Node3D.new()
			fc.name = "FruitCluster"
			fc.visible = int(p.get("fruit_count", 3)) > 0
			var fcol := Color.html(String(db.get_item(String(p.get("fruit_id", "fruit_apple"))).get("color", "#D4645C"))) if db != null else Color(0.84, 0.39, 0.36)
			for off in [Vector3(-0.54, 2.58, 0.48), Vector3(0.52, 2.75, 0.42), Vector3(0.02, 3.12, 0.58)]:
				var fr := _make_box_mesh(Vector3(0.28, 0.28, 0.28), fcol)
				fr.position = off; fc.add_child(fr)
			root.add_child(fc)
		return root

	if kind == "rock":
		var rh := absi(cx * 31337 ^ cz * 179424673)
		var inst := _instantiate_catalog_block("env_mossy_boulders", "slate_rocks" if (rh % 3 == 0) else "default")
		if inst != null:
			inst.rotation_degrees.y = float(rh % 360)
			inst.scale = Vector3.ONE * 1.42
			root.add_child(inst)
		return root

	if kind == "flower":
		var fh := absi(cx * 919 ^ cz * 4211)
		var fvars := ["default", "lavender_field", "coral_poppies"]
		var inst := _instantiate_catalog_block("env_wildflower_patch", fvars[fh % fvars.size()])
		if inst != null:
			inst.rotation_degrees.y = float(fh % 360)
			inst.scale = Vector3.ONE * 1.25
			root.add_child(inst)
		return root

	if kind == "weed":
		var wh := absi(cx * 1619 ^ cz * 3571)
		var inst := _instantiate_catalog_block("env_tall_grass_tuft", "golden_wheat" if (wh % 4 == 0) else "default")
		if inst != null:
			inst.rotation_degrees.y = float(wh % 360)
			inst.scale = Vector3.ONE * 1.15
			root.add_child(inst)
		else:
			for off in [Vector3(-0.22, 0.14, 0.10), Vector3(0.18, 0.18, -0.08), Vector3(0.0, 0.15, 0.16)]:
				var tuft := _make_box_mesh(Vector3(0.20, 0.30, 0.14), Color(0.42, 0.62, 0.32))
				tuft.position = off; tuft.rotation.y = off.x * 2.5; root.add_child(tuft)
		return root

	if kind == "ground_item" or kind == "shell":
		var iid := String(p.get("item_id", ""))
		var model := IsleItemModelForgeScript.build_item_model(iid, db, catalog, String(p.get("variant", "")))
		model.scale = Vector3.ONE * (0.95 if kind == "shell" else 0.85)
		root.add_child(model)
		return root

	if kind == "furniture":
		var iid := String(p.get("item_id", ""))
		var model := IsleItemModelForgeScript.build_item_model(iid, db, catalog, String(p.get("variant", "")))
		root.add_child(model)
		return root

	return root


func _instantiate_catalog_block(bid: String, variant: String = "default") -> Node3D:
	if catalog == null or bid.is_empty():
		return null
	var blk := catalog.get_block(bid)
	if blk.is_empty():
		return null
	var remap := catalog.resolve_variant_remap(bid, variant) if not variant.is_empty() else {}
	var glass_mode := String(blk.get("glass_mode", "warm"))
	var inst: Node3D = null
	if catalog.is_ugc_procedural(bid):
		var ugc_pkg: Dictionary = UgcProceduralAssetBuilder.instantiate_ugc_node(catalog, blk, int(blk.get("default_seed", 101)), {}, remap, false)
		inst = ugc_pkg.get("node", null) as Node3D
	else:
		var packed := catalog.get_cached_glb_scene(bid)
		if packed != null:
			inst = packed.instantiate() as Node3D
	if inst != null and not catalog.is_ugc_procedural(bid):
		ValleySceneLoader.bind_block_materials_with_catalog(catalog, inst, glass_mode, remap, false, false)
	return inst


func sync_living_critters_and_sky(fishing: Variant, bugs: Variant, sky_gifts: Variant, player_actor: ValleyResidentActor = null) -> void:
	if _critters_root == null or tile_map == null:
		return
	# 1. Underwater Fish Shadows + Real 3D Fishing Line from RodTipAnchor + Splash Ripples!
	var want_fish: Dictionary = {}
	if fishing != null:
		var shadows: Dictionary = fishing.get("active_shadows") as Dictionary
		for uid in shadows.keys():
			var s := shadows[uid] as Dictionary
			want_fish[uid] = true
			if not _fish_nodes.has(uid) or not is_instance_valid(_fish_nodes[uid]):
				var fn := _build_articulated_fish_shadow(clampi(int(s.get("shadow", 2)), 1, 7))
				_critters_root.add_child(fn)
				_fish_nodes[uid] = fn
			var node_f := _fish_nodes[uid] as Node3D
			var wp: Vector3 = s["world_pos"] as Vector3
			var ai_s := String(s.get("ai_state", "idle"))
			var f_ang := float(s.get("facing", 0.0))
			var lunge := float(s.get("nibble_lunge", 0.0))
			var idle_drift := Vector3(sin(_time_acc * 1.3 + float(sh_sz_hash(uid))) * 0.12, 0.0, cos(_time_acc * 1.0 + float(sh_sz_hash(uid))) * 0.10) if ai_s == "idle" else Vector3.ZERO
			var lunge_off := Vector3(sin(f_ang) * lunge, 0.0, cos(f_ang) * lunge)
			node_f.position = Vector3(wp.x + idle_drift.x + lunge_off.x, wp.y + 0.09, wp.z + idle_drift.z + lunge_off.z)
			node_f.rotation.y = f_ang
			# Articulated swishing tail fin (faster when approaching/nibbling/biting!)
			var tail_piv := node_f.get_node_or_null("TailPivot") as Node3D
			if tail_piv != null:
				var swish_spd := 18.0 if ai_s in ["approaching", "nibbling", "biting"] else 6.8
				var swish_amp := 0.42 if ai_s in ["approaching", "nibbling", "biting"] else 0.24
				tail_piv.rotation.y = sin(_time_acc * swish_spd + float(sh_sz_hash(uid))) * swish_amp

		var cstate := String(fishing.get("cast_state"))
		if player_actor != null and is_instance_valid(player_actor) and player_actor.has_method("set_fishing_motion_phase"):
			var actor_phase := ""
			if cstate in ["floating", "noticing", "approaching", "waiting"]:
				actor_phase = "waiting"
			elif cstate == "nibbling":
				actor_phase = "nibbling"
			elif cstate == "biting":
				actor_phase = "biting"
			var bpos_sync: Vector3 = fishing.get("cast_bobber_pos") as Vector3
			player_actor.call("set_fishing_motion_phase", actor_phase, bpos_sync)
		if cstate != "idle":
			if _bobber_node == null or not is_instance_valid(_bobber_node):
				_bobber_node = Node3D.new()
				var top_b := _make_box_mesh(Vector3(0.22, 0.14, 0.22), Color("#EE895C"), true)
				top_b.position = Vector3(0.0, 0.11, 0.0)
				_bobber_node.add_child(top_b)
				var bot_b := _make_box_mesh(Vector3(0.22, 0.11, 0.22), Color("#FAF4E6"))
				_bobber_node.add_child(bot_b)
				_critters_root.add_child(_bobber_node)

				_splash_ring_a = _make_ring_mesh(0.32, 0.05)
				_splash_ring_a.material_override = _mat_splash
				_critters_root.add_child(_splash_ring_a)
				_splash_ring_b = _make_ring_mesh(0.52, 0.05)
				_splash_ring_b.material_override = _mat_splash
				_critters_root.add_child(_splash_ring_b)

				_fishing_line_mi = MeshInstance3D.new()
				var lm := BoxMesh.new()
				lm.size = Vector3(0.025, 0.025, 1.0)
				_fishing_line_mi.mesh = lm
				_fishing_line_mi.material_override = _mat_line
				_critters_root.add_child(_fishing_line_mi)

			_bobber_node.visible = true
			var bpos: Vector3 = fishing.get("cast_bobber_pos") as Vector3
			var dip := 0.15 if cstate == "biting" else (0.19 if cstate == "nibbling" else (0.24 + sin(_time_acc * 3.8) * 0.025))
			var b_live := Vector3(bpos.x, bpos.y + dip, bpos.z)
			_bobber_node.position = b_live

			# Authentic ACNH water ripples: subtle ring on notice/nibble, big twin splash on plunge bite!
			var ripple_active := (cstate in ["noticing", "nibbling", "biting"])
			_splash_ring_a.visible = ripple_active
			_splash_ring_b.visible = (cstate == "biting")
			if ripple_active:
				var spd_r := 3.4 if cstate == "biting" else 2.2
				var p1 := fmod(_time_acc * spd_r, 1.0)
				_splash_ring_a.position = Vector3(bpos.x, bpos.y + 0.11, bpos.z)
				_splash_ring_a.scale = Vector3.ONE * (0.55 + p1 * (1.85 if cstate == "biting" else 1.15))
				var p2 := fmod(_time_acc * spd_r + 0.5, 1.0)
				_splash_ring_b.position = Vector3(bpos.x, bpos.y + 0.11, bpos.z)
				_splash_ring_b.scale = Vector3.ONE * (0.75 + p2 * 2.35)

			# Crisp 3D fishing line from player's RodTipAnchor to bobber
			var tip_pos := b_live + Vector3(0.0, 1.8, 1.2)
			if player_actor != null and is_instance_valid(player_actor):
				var tip_node := player_actor.find_child("RodTipAnchor", true, false) as Node3D
				if tip_node != null and tip_node.is_inside_tree():
					tip_pos = tip_node.global_position
				else:
					tip_pos = player_actor.current_anchor_pos + Vector3(0.0, 1.85, 0.0)
			var delta_v := b_live - tip_pos
			var dist := delta_v.length()
			if dist > 0.05:
				_fishing_line_mi.visible = true
				_fishing_line_mi.position = (tip_pos + b_live) * 0.5
				var up_ref := Vector3.UP if absf(delta_v.normalized().dot(Vector3.UP)) < 0.96 else Vector3.RIGHT
				_fishing_line_mi.look_at(b_live, up_ref)
				_fishing_line_mi.scale = Vector3(1.0, 1.0, dist)
			else:
				_fishing_line_mi.visible = false
		else:
			if _bobber_node != null and is_instance_valid(_bobber_node): _bobber_node.visible = false
			if _fishing_line_mi != null and is_instance_valid(_fishing_line_mi): _fishing_line_mi.visible = false
			if _splash_ring_a != null and is_instance_valid(_splash_ring_a): _splash_ring_a.visible = false
			if _splash_ring_b != null and is_instance_valid(_splash_ring_b): _splash_ring_b.visible = false

	for old_f in _fish_nodes.keys():
		if not want_fish.has(old_f):
			if is_instance_valid(_fish_nodes[old_f]): (_fish_nodes[old_f] as Node3D).queue_free()
			_fish_nodes.erase(old_f)

	# 2. Procedural Animated 3D Bugs (incl. multi-wasp buzzing swarms & tarantula rear-up threat stance!)
	var want_bugs: Dictionary = {}
	if bugs != null and db != null:
		var abugs: Dictionary = bugs.get("active_bugs") as Dictionary
		for uid in abugs.keys():
			var b := abugs[uid] as Dictionary
			want_bugs[uid] = true
			var is_sw := bool(b.get("is_swarm", false))
			if not _bug_nodes.has(uid) or not is_instance_valid(_bug_nodes[uid]):
				var bdef := db.get_bug(String(b.get("bug_id", "")))
				var bn: Node3D
				if is_sw:
					bn = Node3D.new()
					bn.name = "WaspSwarm_" + String(uid)
					for wi in range(3):
						var wsub := IsleBugGeneratorScript.build_bug_node(bdef, false)
						wsub.name = "Wasp_%d" % wi
						wsub.scale = Vector3.ONE * 1.15
						bn.add_child(wsub)
				else:
					bn = IsleBugGeneratorScript.build_bug_node(bdef, false)
				_critters_root.add_child(bn)
				_bug_nodes[uid] = bn
			var node_b := _bug_nodes[uid] as Node3D
			node_b.position = b["world_pos"] as Vector3
			if is_sw:
				for wi in range(node_b.get_child_count()):
					var wc := node_b.get_child(wi) as Node3D
					var ang := _time_acc * 14.0 + float(wi) * TAU / 3.0
					wc.position = Vector3(cos(ang) * 0.34, sin(_time_acc * 19.0 + float(wi)) * 0.16, sin(ang) * 0.34)
					wc.rotation.y = -ang
					IsleBugGeneratorScript.animate_bug(wc, _time_acc * 1.8, float(wi))
			else:
				var ai_b := String(b.get("ai_state", "idle"))
				node_b.rotation.x = -0.38 if ai_b == "threat" else 0.0
				IsleBugGeneratorScript.animate_bug(node_b, _time_acc, float(b.get("phase", 0.0)))
	for old_b in _bug_nodes.keys():
		if not want_bugs.has(old_b):
			if is_instance_valid(_bug_nodes[old_b]): (_bug_nodes[old_b] as Node3D).queue_free()
			_bug_nodes.erase(old_b)

	# 3. Drifting Colored Balloon Present + Ground Aiming Shadow
	if sky_gifts != null and bool(sky_gifts.get("balloon_active")):
		if _balloon_node == null or not is_instance_valid(_balloon_node):
			_balloon_node = Node3D.new()
			var sph := MeshInstance3D.new()
			var sm := SphereMesh.new(); sm.radius = 0.62; sm.height = 1.24; sm.radial_segments = 12; sm.rings = 8
			sph.mesh = sm; sph.name = "BalloonOrb"
			sph.position = Vector3(0.0, 0.95, 0.0)
			_balloon_node.add_child(sph)
			var box := _make_box_mesh(Vector3(0.55, 0.50, 0.55), Color(0.94, 0.86, 0.62))
			box.position = Vector3(0.0, -0.35, 0.0)
			_balloon_node.add_child(box)
			_critters_root.add_child(_balloon_node)
		if _balloon_shadow == null or not is_instance_valid(_balloon_shadow):
			_balloon_shadow = _make_box_mesh(Vector3(1.15, 0.05, 1.15), Color(0.24, 0.22, 0.20, 0.55))
			_critters_root.add_child(_balloon_shadow)
		var bc: Vector2 = sky_gifts.get("balloon_cell_f") as Vector2
		var wx := IsleTileMapScript.ORIGIN_X + (bc.x + 0.5) * IsleTileMapScript.TILE_SIZE_M
		var wz := IsleTileMapScript.ORIGIN_Z + (bc.y + 0.5) * IsleTileMapScript.TILE_SIZE_M
		var wy := tile_map.world_surface_y(wx, wz)
		_balloon_node.visible = true
		_balloon_node.position = Vector3(wx, wy + 5.2 + sin(_time_acc * 2.4) * 0.24, wz)
		var orb := _balloon_node.get_node_or_null("BalloonOrb") as MeshInstance3D
		if orb != null:
			var col_name := String(sky_gifts.get("balloon_color"))
			var bc_col := Color("#E25A4E") if col_name == "red" else (Color("#528EC4") if col_name == "blue" else (Color("#ECC448") if col_name == "yellow" else Color("#62B474")))
			var m_b := StandardMaterial3D.new(); m_b.albedo_color = bc_col; m_b.roughness = 0.65
			orb.material_override = m_b
		_balloon_shadow.visible = true
		_balloon_shadow.position = Vector3(wx, wy + 0.05, wz)
	else:
		if _balloon_node != null and is_instance_valid(_balloon_node): _balloon_node.visible = false
		if _balloon_shadow != null and is_instance_valid(_balloon_shadow): _balloon_shadow.visible = false


func _build_articulated_fish_shadow(sh_sz: int) -> Node3D:
	## Authentic ACNH underwater fish shadow: unmistakable rounded head (+Z), tapered torso,
	## pectoral side fins (sizes 4..7), articulated swishing caudal tail fin (-Z), and shark dorsal fin (size 7)!
	var fn := Node3D.new()
	var sc := 1.12 + float(sh_sz - 1) * 0.24
	var col_sh := Color(0.14, 0.24, 0.34, 1.0)
	var col_fin := Color(0.18, 0.30, 0.40, 1.0)

	# Rounded head (+Z nose so players can read heading at a glance!)
	var head := _make_box_mesh(Vector3(0.32 * sc, 0.08, 0.34 * sc), col_sh, true)
	head.position = Vector3(0.0, 0.0, 0.28 * sc)
	fn.add_child(head)
	var snout := _make_box_mesh(Vector3(0.20 * sc, 0.07, 0.18 * sc), col_sh, true)
	snout.position = Vector3(0.0, 0.0, 0.48 * sc)
	fn.add_child(snout)

	# Streamlined torso
	var torso := _make_box_mesh(Vector3(0.28 * sc, 0.08, 0.48 * sc), col_sh, true)
	torso.position = Vector3(0.0, 0.0, -0.06 * sc)
	fn.add_child(torso)

	# Subtle pectoral fins for medium/large shadows (4..7)
	if sh_sz >= 4:
		for sx in [-1.0, 1.0]:
			var pfin := _make_box_mesh(Vector3(0.18 * sc, 0.04, 0.14 * sc), col_fin, true)
			pfin.position = Vector3(sx * 0.21 * sc, 0.0, 0.10 * sc)
			pfin.rotation_degrees.y = sx * -28.0
			fn.add_child(pfin)

	# Articulated TailPivot + flared caudal fin (-Z)
	var tpiv := Node3D.new()
	tpiv.name = "TailPivot"
	tpiv.position = Vector3(0.0, 0.0, -0.30 * sc)
	fn.add_child(tpiv)
	var ped := _make_box_mesh(Vector3(0.14 * sc, 0.07, 0.22 * sc), col_sh, true)
	ped.position = Vector3(0.0, 0.0, -0.10 * sc)
	tpiv.add_child(ped)
	var fluke_l := _make_box_mesh(Vector3(0.14 * sc, 0.05, 0.24 * sc), col_fin, true)
	fluke_l.position = Vector3(-0.07 * sc, 0.0, -0.26 * sc)
	fluke_l.rotation_degrees.y = 22.0
	tpiv.add_child(fluke_l)
	var fluke_r := _make_box_mesh(Vector3(0.14 * sc, 0.05, 0.24 * sc), col_fin, true)
	fluke_r.position = Vector3(0.07 * sc, 0.0, -0.26 * sc)
	fluke_r.rotation_degrees.y = -22.0
	tpiv.add_child(fluke_r)

	# Protruding Shark Dorsal Fin breaking the water surface for Shadow Size 7!
	if sh_sz == 7:
		var fin := _make_box_mesh(Vector3(0.08, 0.42, 0.30), Color(0.24, 0.30, 0.36))
		fin.position = Vector3(0.0, 0.20, 0.04 * sc)
		fin.rotation_degrees.x = -18.0
		fn.add_child(fin)
	return fn


func play_fish_catch_arc(fish_id: String, start_pos: Vector3, player_pos: Vector3, variant_override: String = "", fish_meta: Dictionary = {}) -> void:
	## Launches the real sculpted procedural 3D fish in a joyful parabolic leap out of the water straight into Clover's hands!
	if _critters_root == null:
		return
	var node := IsleItemModelForgeScript.build_item_model(fish_id, db, catalog, variant_override, fish_meta)
	node.position = start_pos
	node.scale = Vector3.ONE * 1.15
	_critters_root.add_child(node)
	_drop_arcs.append({
		"node": node,
		"start": start_pos,
		"end": player_pos + Vector3(0.0, 1.35, 0.15),
		"t": 0.0,
		"dur": 0.56,
	})
	# Sparkling water droplets bursting at the catch point
	for i in range(6):
		var a := float(i) * TAU / 6.0
		var dr := _make_box_mesh(Vector3(0.12, 0.12, 0.12), Color("#EBF7FA"), true)
		dr.position = start_pos + Vector3(0.0, 0.12, 0.0)
		_critters_root.add_child(dr)
		_craft_puffs.append({
			"node": dr,
			"vel": Vector3(cos(a) * 1.6, 2.2 + float(i % 2) * 0.5, sin(a) * 1.6),
			"t": 0.0,
			"dur": 0.42,
		})


func play_bug_catch_arc(bug_id: String, start_pos: Vector3, player_pos: Vector3) -> void:
	if _critters_root == null:
		return
	var node := IsleItemModelForgeScript.build_item_model(bug_id, db, catalog)
	node.position = start_pos
	node.scale = Vector3.ONE * 1.1
	_critters_root.add_child(node)
	_drop_arcs.append({
		"node": node,
		"start": start_pos,
		"end": player_pos + Vector3(0.0, 1.35, 0.15),
		"t": 0.0,
		"dur": 0.46,
	})


func _make_ring_mesh(radius: float, thickness: float) -> MeshInstance3D:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var segs := 16
	var r0 := maxf(0.05, radius - thickness)
	var r1 := radius
	for i in range(segs):
		var a0 := float(i) * TAU / float(segs)
		var a1 := float(i + 1) * TAU / float(segs)
		var p0 := Vector3(cos(a0) * r0, 0.0, sin(a0) * r0)
		var p1 := Vector3(cos(a0) * r1, 0.0, sin(a0) * r1)
		var p2 := Vector3(cos(a1) * r1, 0.0, sin(a1) * r1)
		var p3 := Vector3(cos(a1) * r0, 0.0, sin(a1) * r0)
		st.set_normal(Vector3.UP)
		st.add_vertex(p0); st.add_vertex(p2); st.add_vertex(p1)
		st.add_vertex(p0); st.add_vertex(p3); st.add_vertex(p2)
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	return mi


func sh_sz_hash(s: String) -> int:
	return s.hash() & 255


func _make_palette_box(sz: Vector3, ramp_name: String) -> MeshInstance3D:
	## 100% MaiValley toon_palette.gdshader procedural mesh box (ZERO flat StandardMaterial3D greybox!)
	if _mat_palette == null or catalog == null:
		return _make_box_mesh(sz, Color("#B89872"))
	var uv := catalog.get_ramp_uv(ramp_name)
	var hx := sz.x * 0.5; var hy := sz.y * 0.5; var hz := sz.z * 0.5
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var v000 := Vector3(-hx, -hy, -hz); var v100 := Vector3(hx, -hy, -hz)
	var v110 := Vector3(hx, hy, -hz); var v010 := Vector3(-hx, hy, -hz)
	var v001 := Vector3(-hx, -hy, hz); var v101 := Vector3(hx, -hy, hz)
	var v111 := Vector3(hx, hy, hz); var v011 := Vector3(-hx, hy, hz)
	var faces := [
		[v010, v110, v111, v011, Vector3.UP],
		[v001, v101, v100, v000, Vector3.DOWN],
		[v011, v111, v101, v001, Vector3(0, 0, 1)],
		[v110, v010, v000, v100, Vector3(0, 0, -1)],
		[v111, v110, v100, v101, Vector3(1, 0, 0)],
		[v010, v011, v001, v000, Vector3(-1, 0, 0)],
	]
	for fc in faces:
		st.set_color(Color.WHITE); st.set_normal(fc[4] as Vector3); st.set_uv(uv)
		st.add_vertex(fc[0] as Vector3); st.add_vertex(fc[1] as Vector3); st.add_vertex(fc[2] as Vector3)
		st.add_vertex(fc[0] as Vector3); st.add_vertex(fc[2] as Vector3); st.add_vertex(fc[3] as Vector3)
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = _mat_palette
	return mi


func _make_box_mesh(sz: Vector3, col: Color, emissive: bool = false) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = sz
	mi.mesh = bm
	var m := StandardMaterial3D.new()
	var safe_c := Color(maxf(col.r, 0.14), maxf(col.g, 0.10), maxf(col.b, 0.10), col.a)
	m.albedo_color = safe_c
	m.roughness = 0.92
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED if emissive else BaseMaterial3D.SHADING_MODE_PER_PIXEL
	if col.a < 0.99:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mi.material_override = m
	return mi
