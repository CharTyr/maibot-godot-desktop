extends Node3D
class_name ValleyWorldVisuals
## Mai Valley · 3D World Visuals for Live Playable Loops
## Renders visible 3D tree & fallen apples, swimming pond fish shadows, 3D fishing line & bobber,
## and multi-stage 3D garden bed soil moisture, sprouts, blooms, and ripe crops.

const UI = preload("res://scripts/valley_pocket_ui_theme.gd")
const ToyboxSfx = preload("res://scripts/valley_toybox_sfx.gd")

var game: Control = null
var scene_loader: ValleySceneLoader = null
var runtime = null

var _fruits_root: Node3D = null
var _fish_shadows_root: Node3D = null
var _stocked_fish_root: Node3D = null
var _garden_root: Node3D = null
var _bobbers_root: Node3D = null
var _cooking_fx_root: Node3D = null
var _table_steam_root: Node3D = null
var _projects_root: Node3D = null
var _cooking_rigs: Dictionary = {} # station_uid -> { "root": Node3D, "puffs": Array[MeshInstance3D], "t": float }
var _table_steam_rigs: Dictionary = {} # item_id -> { "root": Node3D, "puffs": Array[MeshInstance3D], "t": float }

var _fish_swim_agents: Array[Dictionary] = []
var _stocked_swim_agents: Array[Dictionary] = []
var _tree_shakes: Dictionary = {} # uid -> { "node": Node3D, "t": float, "dur": float, "orig_rot_z": float }
var _mailbox_flag_rig: Dictionary = {} # { "pivot": Node3D, "mat_pennant": StandardMaterial3D, "raised": bool, "tween": Tween, "host_uid": String }
var _bobber_rigs: Dictionary = {} # cast_id -> { "root": Node3D, "bobber": MeshInstance3D, "line": MeshInstance3D, "splash": Node3D }
var _known_ground_fruits: Dictionary = {}
var _fruits_bootstrapped: bool = false
var _fruits_tracked_scene: String = ""
var _apple_drops: Array[Dictionary] = []
var _ceremony_puffs: Array[Dictionary] = []
var _ripe_sparkles: Array[Node3D] = []
var _sim_t: float = 0.0
var _campfire_crackle_cd: float = 1.4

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

	_stocked_fish_root = Node3D.new()
	_stocked_fish_root.name = "WorldStockedFishRoot"
	add_child(_stocked_fish_root)

	_garden_root = Node3D.new()
	_garden_root.name = "WorldGardenCropsRoot"
	add_child(_garden_root)

	_bobbers_root = Node3D.new()
	_bobbers_root.name = "WorldFishingBobbersRoot"
	add_child(_bobbers_root)

	_cooking_fx_root = Node3D.new()
	_cooking_fx_root.name = "WorldCookingFxRoot"
	add_child(_cooking_fx_root)

	_table_steam_root = Node3D.new()
	_table_steam_root.name = "WorldTableSteamRoot"
	add_child(_table_steam_root)

	_projects_root = Node3D.new()
	_projects_root.name = "WorldIslandProjectsRoot"
	add_child(_projects_root)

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
			"fabric_teal": col = Color("#68AEA8")
			"brass_gold": col = Color("#EAC465")
			"iron_dark": col = Color("#4D5366")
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
	_clear_children(_table_steam_root)
	_cooking_rigs.clear()
	_table_steam_rigs.clear()
	_fruits_bootstrapped = false
	_known_ground_fruits.clear()
	_apple_drops.clear()
	_tree_shakes.clear()
	_ceremony_puffs.clear()
	_sync_fruits()
	_sync_fish_shadows()
	_sync_stocked_fish()
	_sync_garden_plants()
	_sync_mailbox_flag(true)
	sync_island_projects()


func sync_island_projects() -> void:
	if _projects_root == null:
		return
	_clear_children(_projects_root)
	if scene_loader == null or runtime == null or runtime.get("island_projects") == null:
		return
	var cur_sc: String = scene_loader.current_scene_path
	if cur_sc.begins_with("guest://") or scene_loader.is_indoor_scene:
		return
	var projs = runtime.island_projects
	if projs.is_completed("wooden_pier"):
		_build_wooden_pier_node()
	if projs.is_completed("seaside_bulletin_board"):
		_build_seaside_bulletin_node()


func _make_solid_mat(hex_s: String, rough: float = 0.72, emit_hex: String = "", emit_e: float = 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
	m.albedo_color = Color(hex_s)
	m.roughness = rough
	if not emit_hex.is_empty() and emit_e > 0.0:
		m.emission_enabled = true
		m.emission = Color(emit_hex)
		m.emission_energy_multiplier = emit_e
	return m


func _build_wooden_pier_node() -> void:
	var root_p := Node3D.new()
	root_p.name = "IslandProjectWoodenPier"
	var base_y: float = _sample_ground_y(-10.20, 1.50, 0.0)
	root_p.position = Vector3(-10.20, base_y, 2.80)
	_projects_root.add_child(root_p)

	var mat_cedar := _make_solid_mat("#A97852", 0.78)
	var mat_oak := _make_solid_mat("#936544", 0.80)
	var mat_piling := _make_solid_mat("#5A3D36", 0.85)
	var mat_rope := _make_solid_mat("#DFC89E", 0.82)
	var mat_brass := _make_solid_mat("#EAC465", 0.45)
	var mat_bulb := _make_solid_mat("#FFE49E", 0.30, "#FFD59A", 1.35)

	# 2 longitudinal stringers + 7 stepped cross planks (1.76m wide x 2.66m long, anchored on north bank z=1.65 jutting over pond to z=4.25)
	for sx in [-0.62, 0.62]:
		var st_mi := MeshInstance3D.new()
		var st_bm := BoxMesh.new()
		st_bm.size = Vector3(0.14, 0.10, 2.60)
		st_mi.mesh = st_bm
		st_mi.material_override = mat_piling
		st_mi.position = Vector3(sx, -0.02, 0.10)
		root_p.add_child(st_mi)

	for pi in range(7):
		var pl_mi := MeshInstance3D.new()
		var pl_bm := BoxMesh.new()
		pl_bm.size = Vector3(1.76, 0.09, 0.32)
		pl_mi.mesh = pl_bm
		pl_mi.material_override = mat_cedar if (pi % 2 == 0) else mat_oak
		pl_mi.position = Vector3(0.0, 0.035, -1.04 + float(pi) * 0.38)
		root_p.add_child(pl_mi)

	# 4 underwater timber pilings plunging to riverbed y=-0.52
	for px in [-0.78, 0.78]:
		for pz in [-0.90, 1.18]:
			var pil := MeshInstance3D.new()
			var pbm := BoxMesh.new()
			pbm.size = Vector3(0.16, 0.66, 0.16)
			pil.mesh = pbm
			pil.material_override = mat_piling
			pil.position = Vector3(px, -0.24, pz)
			root_p.add_child(pil)

	# 2 front mooring bollards with coiled hemp rope
	for mx in [-0.78, 0.78]:
		var bol := MeshInstance3D.new()
		var bbm := BoxMesh.new()
		bbm.size = Vector3(0.17, 0.48, 0.17)
		bol.mesh = bbm
		bol.material_override = mat_piling
		bol.position = Vector3(mx, 0.31, 1.24)
		root_p.add_child(bol)
		var rp := MeshInstance3D.new()
		var rbm := BoxMesh.new()
		rbm.size = Vector3(0.22, 0.09, 0.22)
		rp.mesh = rbm
		rp.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		rp.material_override = mat_rope
		rp.position = Vector3(mx, 0.38, 1.24)
		root_p.add_child(rp)

	# Front-right brass harbor lantern + warm beacon glow
	var l_post := MeshInstance3D.new()
	var lp_bm := BoxMesh.new()
	lp_bm.size = Vector3(0.09, 0.56, 0.09)
	l_post.mesh = lp_bm
	l_post.material_override = mat_piling
	l_post.position = Vector3(0.76, 0.74, 1.24)
	root_p.add_child(l_post)

	var l_cap := MeshInstance3D.new()
	var lc_bm := BoxMesh.new()
	lc_bm.size = Vector3(0.26, 0.08, 0.26)
	l_cap.mesh = lc_bm
	l_cap.material_override = mat_brass
	l_cap.position = Vector3(0.76, 1.08, 1.24)
	root_p.add_child(l_cap)

	var l_core := MeshInstance3D.new()
	var lco_bm := BoxMesh.new()
	lco_bm.size = Vector3(0.18, 0.20, 0.18)
	l_core.mesh = lco_bm
	l_core.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	l_core.material_override = mat_bulb
	l_core.position = Vector3(0.76, 0.94, 1.24)
	root_p.add_child(l_core)

	var lantern_light := OmniLight3D.new()
	lantern_light.light_color = Color("#FFD59A")
	lantern_light.light_energy = 1.25
	lantern_light.omni_range = 4.2
	lantern_light.shadow_enabled = false
	lantern_light.position = Vector3(0.76, 0.98, 1.24)
	root_p.add_child(lantern_light)

	# Walkable deck collider ONLY (strictly NOT LAYER_WORLD_SOLID so water clicks & fishing remain 100% clear!)
	var deck_body := StaticBody3D.new()
	deck_body.name = "PierDeckWalkable"
	deck_body.collision_layer = ValleyPhysicsContract.LAYER_WALKABLE_SURFACE | ValleyPhysicsContract.LAYER_INTERACTIVE_DEVICE
	deck_body.collision_mask = 0
	var deck_col := CollisionShape3D.new()
	var deck_box := BoxShape3D.new()
	deck_box.size = Vector3(1.76, 0.12, 2.64)
	deck_col.shape = deck_box
	deck_col.position = Vector3(0.0, 0.04, 0.10)
	deck_body.add_child(deck_col)
	root_p.add_child(deck_body)


func _build_seaside_bulletin_node() -> void:
	var root_b := Node3D.new()
	root_b.name = "IslandProjectBulletinBoard"
	var base_y: float = _sample_ground_y(0.15, 6.45, 0.0)
	root_b.position = Vector3(0.15, base_y, 6.45)
	root_b.rotation_degrees = Vector3(0.0, 4.0, 0.0)
	_projects_root.add_child(root_b)

	var mat_stone := _make_solid_mat("#B8ADA0", 0.88)
	var mat_wood := _make_solid_mat("#7B5642", 0.78)
	var mat_cork := _make_solid_mat("#C89B6E", 0.84)
	var mat_roof := _make_solid_mat("#C96B49", 0.72)
	var mat_pin := _make_solid_mat("#EE895C", 0.55)
	var mat_bulb := _make_solid_mat("#FFE39F", 0.35, "#FFE39F", 0.85)

	# Stone grounding plinth
	var pl := MeshInstance3D.new()
	var plm := BoxMesh.new()
	plm.size = Vector3(1.76, 0.12, 0.46)
	pl.mesh = plm
	pl.material_override = mat_stone
	pl.position = Vector3(0.0, 0.06, 0.0)
	root_b.add_child(pl)

	# Dual posts
	for px in [-0.74, 0.74]:
		var post := MeshInstance3D.new()
		var pbm := BoxMesh.new()
		pbm.size = Vector3(0.14, 1.88, 0.14)
		post.mesh = pbm
		post.material_override = mat_wood
		post.position = Vector3(px, 0.94, 0.0)
		root_b.add_child(post)

	# Frame & corkboard backing
	var frm := MeshInstance3D.new()
	var fbm := BoxMesh.new()
	fbm.size = Vector3(1.48, 0.96, 0.14)
	frm.mesh = fbm
	frm.material_override = mat_wood
	frm.position = Vector3(0.0, 1.32, 0.0)
	root_b.add_child(frm)

	var cork := MeshInstance3D.new()
	var cbm := BoxMesh.new()
	cbm.size = Vector3(1.30, 0.78, 0.16)
	cork.mesh = cbm
	cork.material_override = mat_cork
	cork.position = Vector3(0.0, 1.32, 0.02)
	root_b.add_child(cork)

	# Stepped terracotta awning roof
	var rf1 := MeshInstance3D.new()
	var rf1m := BoxMesh.new()
	rf1m.size = Vector3(1.84, 0.14, 0.50)
	rf1.mesh = rf1m
	rf1.material_override = mat_roof
	rf1.position = Vector3(0.0, 1.90, 0.02)
	root_b.add_child(rf1)

	var rf2 := MeshInstance3D.new()
	var rf2m := BoxMesh.new()
	rf2m.size = Vector3(1.56, 0.12, 0.34)
	rf2.mesh = rf2m
	rf2.material_override = mat_roof
	rf2.position = Vector3(0.0, 2.02, 0.0)
	root_b.add_child(rf2)

	# 3 stepped pixel notes + coral pin
	var note_specs: Array[Dictionary] = [
		{"pos": Vector3(-0.38, 1.40, 0.115), "sz": Vector3(0.32, 0.36, 0.02), "col": "#FAF8F0"},
		{"pos": Vector3(0.04, 1.24, 0.115), "sz": Vector3(0.34, 0.30, 0.02), "col": "#DCEAD8"},
		{"pos": Vector3(0.42, 1.42, 0.115), "sz": Vector3(0.28, 0.34, 0.02), "col": "#F7E3B5"},
	]
	for ns in note_specs:
		var nm := MeshInstance3D.new()
		var nbm := BoxMesh.new()
		nbm.size = ns["sz"]
		nm.mesh = nbm
		nm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		nm.material_override = _make_solid_mat(String(ns["col"]), 0.70)
		nm.position = ns["pos"]
		root_b.add_child(nm)

	var pin_mi := MeshInstance3D.new()
	var pin_bm := BoxMesh.new()
	pin_bm.size = Vector3(0.07, 0.07, 0.05)
	pin_mi.mesh = pin_bm
	pin_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	pin_mi.material_override = mat_pin
	pin_mi.position = Vector3(-0.38, 1.54, 0.13)
	root_b.add_child(pin_mi)

	# Flanking fairy-light posts & 5 warm amber bulbs framing the bulletin board cleanly (clear of bench at x=3.15!)
	var mat_cord := _make_solid_mat("#4D3630", 0.85)
	var posts_world: Array[Vector3] = [Vector3(-1.02, base_y, 6.40), Vector3(1.32, base_y, 6.40)]
	for pw in posts_world:
		var fp := MeshInstance3D.new()
		var fp_bm := BoxMesh.new()
		fp_bm.size = Vector3(0.11, 2.38, 0.11)
		fp.mesh = fp_bm
		fp.material_override = mat_wood
		fp.position = pw + Vector3(0.0, 1.19, 0.0)
		_projects_root.add_child(fp)

	var cord_mi := MeshInstance3D.new()
	var cord_bm := BoxMesh.new()
	cord_bm.size = Vector3(2.34, 0.035, 0.035)
	cord_mi.mesh = cord_bm
	cord_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	cord_mi.material_override = mat_cord
	cord_mi.position = Vector3(0.15, base_y + 2.30, 6.40)
	_projects_root.add_child(cord_mi)

	for bi in range(5):
		var t: float = float(bi + 1) / 6.0
		var bp: Vector3 = posts_world[0].lerp(posts_world[1], t)
		var sag: float = -sin(t * PI) * 0.16
		var bulb := MeshInstance3D.new()
		var b_bm := BoxMesh.new()
		b_bm.size = Vector3(0.11, 0.11, 0.11)
		bulb.mesh = b_bm
		bulb.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		bulb.material_override = mat_bulb
		bulb.position = Vector3(bp.x, base_y + 2.24 + sag, bp.z)
		_projects_root.add_child(bulb)

	var fairy_l := OmniLight3D.new()
	fairy_l.light_color = Color("#FFE39F")
	fairy_l.light_energy = 0.85
	fairy_l.omni_range = 4.2
	fairy_l.shadow_enabled = false
	fairy_l.position = Vector3(0.15, base_y + 2.15, 6.42)
	_projects_root.add_child(fairy_l)

	# Clickable interactive StaticBody3D so players can left-click the bulletin board directly
	var click_b := StaticBody3D.new()
	click_b.name = "BulletinBoardInteractable"
	click_b.collision_layer = ValleyPhysicsContract.LAYER_INTERACTIVE_DEVICE
	click_b.collision_mask = 0
	click_b.set_meta("inst_uid", "island_bulletin_board_01")
	click_b.set_meta("island_bulletin", true)
	var col_s := CollisionShape3D.new()
	var c_box := BoxShape3D.new()
	c_box.size = Vector3(1.80, 2.10, 0.56)
	col_s.shape = c_box
	col_s.position = Vector3(0.0, 1.05, 0.0)
	click_b.add_child(col_s)
	root_b.add_child(click_b)


func sync_mailbox_flag() -> void:
	_sync_mailbox_flag(false)


func _find_mailbox_record() -> Dictionary:
	if scene_loader == null:
		return {}
	for rec in scene_loader.spawned_records:
		if not (rec is Dictionary):
			continue
		var d: Dictionary = rec.get("data", {}) if rec.get("data", null) is Dictionary else {}
		var uid_s: String = String(rec.get("uid", d.get("inst_uid", "")))
		var bid_s: String = String(d.get("id", "")).to_lower()
		if uid_s == "starter_path_mailbox_01" or uid_s == "starter_mailbox_01" or ("mailbox" in bid_s):
			return rec
	return {}


func _sync_mailbox_flag(immediate: bool = false) -> void:
	if scene_loader == null or runtime == null or runtime.mailbox == null:
		_mailbox_flag_rig.clear()
		return
	var cur_sc: String = scene_loader.current_scene_path
	if cur_sc.begins_with("guest://") or scene_loader.is_indoor_scene:
		_mailbox_flag_rig.clear()
		return
	var rec: Dictionary = _find_mailbox_record()
	if rec.is_empty():
		_mailbox_flag_rig.clear()
		return
	var host_node: Node3D = rec.get("node", null) as Node3D
	if host_node == null or not is_instance_valid(host_node):
		_mailbox_flag_rig.clear()
		return
	var host_uid: String = String(rec.get("uid", ""))
	var pivot: Node3D = host_node.get_node_or_null("MailboxUnreadFlagPivot") as Node3D
	var mat_pennant: StandardMaterial3D = null
	if pivot == null:
		pivot = Node3D.new()
		pivot.name = "MailboxUnreadFlagPivot"
		# Mounted cleanly on the front-left shoulder outside GLB's static right-side fixture (x=0.312..0.384)
		# and clear of the neighboring lantern post on +X, with zero coplanar mesh overlap.
		pivot.position = Vector3(-0.35, 1.74, 0.24)
		host_node.add_child(pivot)

		var mat_pin := StandardMaterial3D.new()
		mat_pin.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
		mat_pin.albedo_color = Color("#D9A84E")
		mat_pin.roughness = 0.55

		var mat_staff := StandardMaterial3D.new()
		mat_staff.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
		mat_staff.albedo_color = Color("#422A2D")
		mat_staff.roughness = 0.72

		mat_pennant = StandardMaterial3D.new()
		mat_pennant.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
		mat_pennant.albedo_color = Color("#D94B38")
		mat_pennant.roughness = 0.58
		mat_pennant.emission_enabled = true
		mat_pennant.emission = Color("#E65F43")
		mat_pennant.emission_energy_multiplier = 0.24

		var mat_trim := StandardMaterial3D.new()
		mat_trim.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
		mat_trim.albedo_color = Color("#FAF8F0")
		mat_trim.roughness = 0.65

		var pin_mi := MeshInstance3D.new()
		pin_mi.name = "FlagPin"
		var pin_m := BoxMesh.new()
		pin_m.size = Vector3(0.08, 0.08, 0.08)
		pin_mi.mesh = pin_m
		pin_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		pin_mi.material_override = mat_pin
		pin_mi.position = Vector3.ZERO
		pivot.add_child(pin_mi)

		var staff_mi := MeshInstance3D.new()
		staff_mi.name = "FlagStaff"
		var staff_m := BoxMesh.new()
		staff_m.size = Vector3(0.06, 0.66, 0.06)
		staff_mi.mesh = staff_m
		staff_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		staff_mi.material_override = mat_staff
		staff_mi.position = Vector3(-0.02, 0.33, 0.0)
		pivot.add_child(staff_mi)

		# Edge-to-edge touching stepped pennant extending -X (main x=[-0.35..-0.05], step x=[-0.47..-0.35], zero overlap)
		var main_mi := MeshInstance3D.new()
		main_mi.name = "FlagPennantMain"
		var main_m := BoxMesh.new()
		main_m.size = Vector3(0.30, 0.26, 0.07)
		main_mi.mesh = main_m
		main_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		main_mi.material_override = mat_pennant
		main_mi.position = Vector3(-0.20, 0.53, 0.0)
		pivot.add_child(main_mi)

		var trim_mi := MeshInstance3D.new()
		trim_mi.name = "FlagPennantTrim"
		var trim_m := BoxMesh.new()
		trim_m.size = Vector3(0.22, 0.06, 0.082)
		trim_mi.mesh = trim_m
		trim_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		trim_mi.material_override = mat_trim
		trim_mi.position = Vector3(-0.20, 0.53, 0.0)
		pivot.add_child(trim_mi)

		var step_mi := MeshInstance3D.new()
		step_mi.name = "FlagPennantStep"
		var step_m := BoxMesh.new()
		step_m.size = Vector3(0.12, 0.16, 0.07)
		step_mi.mesh = step_m
		step_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		step_mi.material_override = mat_pennant
		step_mi.position = Vector3(-0.41, 0.56, 0.0)
		pivot.add_child(step_mi)
	else:
		var main_ex: MeshInstance3D = pivot.get_node_or_null("FlagPennantMain") as MeshInstance3D
		if main_ex != null and main_ex.material_override is StandardMaterial3D:
			mat_pennant = main_ex.material_override as StandardMaterial3D

	var should_raise: bool = runtime.mailbox.has_unread_or_unclaimed()
	var prev_raised: bool = bool(_mailbox_flag_rig.get("raised", not should_raise))
	var prev_tw: Variant = _mailbox_flag_rig.get("tween", null)
	if prev_tw is Tween and is_instance_valid(prev_tw):
		(prev_tw as Tween).kill()
	if mat_pennant != null:
		mat_pennant.emission_energy_multiplier = 0.16 if should_raise else 0.0

	var target_rot: Vector3 = Vector3(0.0, 0.0, -3.0) if should_raise else Vector3(88.0, 0.0, 0.0)
	var new_tw: Tween = null
	if immediate or (not pivot.is_inside_tree()) or (prev_raised == should_raise and _mailbox_flag_rig.get("host_uid", "") == host_uid):
		pivot.rotation_degrees = target_rot
	else:
		if should_raise:
			new_tw = pivot.create_tween().set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
			new_tw.tween_property(pivot, "rotation_degrees", target_rot, 0.26)
		else:
			new_tw = pivot.create_tween().set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN_OUT)
			new_tw.tween_property(pivot, "rotation_degrees", target_rot, 0.22)

	_mailbox_flag_rig = {
		"pivot": pivot,
		"mat_pennant": mat_pennant,
		"raised": should_raise,
		"tween": new_tw,
		"host_uid": host_uid,
	}


func sync_fruits() -> void:
	_sync_fruits()


func sync_stocked_fish() -> void:
	_sync_stocked_fish()


func sync_garden_plants() -> void:
	_sync_garden_plants()


func _sync_fruits() -> void:
	_clear_children(_fruits_root)
	_apple_drops.clear()
	if scene_loader == null or runtime == null or runtime.foraging == null:
		return
	var sc_path: String = scene_loader.current_scene_path
	if sc_path != _fruits_tracked_scene:
		_fruits_tracked_scene = sc_path
		_fruits_bootstrapped = false
		_known_ground_fruits.clear()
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
	var next_ground_set: Dictionary = {}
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
			next_ground_set[fuid] = true
			var p_v: Variant = f.get("pos", Vector3.ZERO)
			var gp: Vector3 = p_v if p_v is Vector3 else Vector3.ZERO
			if p_v is Array and (p_v as Array).size() >= 3:
				var pa: Array = p_v as Array
				gp = Vector3(float(pa[0]), float(pa[1]), float(pa[2]))
			var gy: float = _sample_ground_y(gp.x, gp.z, gp.y)
			var ground_apple: Node3D = _build_apple_mesh_node(0.33, true, fuid)
			ground_apple.position = Vector3(gp.x, gy + 0.04, gp.z)
			_fruits_root.add_child(ground_apple)
			if _fruits_bootstrapped and not _known_ground_fruits.has(fuid):
				var v_wrap: Node3D = ground_apple.get_node_or_null("AppleVisualWrap") as Node3D
				if v_wrap != null:
					var start_off := Vector3(0.0, 1.85, 0.0)
					var tid_g: String = String(f.get("tree_id", ""))
					var slot_g: int = int(f.get("fruit_slot", 0))
					var rec_g: Dictionary = scene_loader.find_record_by_uid(tid_g)
					if not rec_g.is_empty() and is_instance_valid(rec_g.get("node", null)):
						var tn_g: Node3D = rec_g["node"] as Node3D
						var br_pos: Vector3 = tn_g.global_position + tree_slot_offsets[slot_g % tree_slot_offsets.size()]
						start_off = br_pos - ground_apple.position
					v_wrap.position = start_off
					var puff_n := Node3D.new()
					puff_n.name = "DropGrassPuff"
					puff_n.visible = false
					for p_off in [Vector3(0.16, 0.04, 0.08), Vector3(-0.15, 0.04, 0.10), Vector3(0.02, 0.04, -0.16)]:
						var pm_i := MeshInstance3D.new()
						var p_bm := BoxMesh.new()
						p_bm.size = Vector3(0.09, 0.07, 0.09)
						pm_i.mesh = p_bm
						pm_i.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
						pm_i.material_override = _get_palette_mat("foliage_meadow", 0)
						pm_i.position = p_off
						puff_n.add_child(pm_i)
					ground_apple.add_child(puff_n)
					_apple_drops.append({
						"wrap": v_wrap,
						"puff": puff_n,
						"start_off": start_off,
						"t": 0.0,
						"dur": 0.52,
					})
	_known_ground_fruits = next_ground_set
	_fruits_bootstrapped = true


func _build_apple_mesh_node(scale_m: float, pickable_ground: bool, fruit_uid: String) -> Node3D:
	var root := Node3D.new()
	root.name = "Fruit_" + fruit_uid

	var vis_wrap := Node3D.new()
	vis_wrap.name = "AppleVisualWrap"
	root.add_child(vis_wrap)

	var body := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(scale_m, scale_m * 0.92, scale_m)
	body.mesh = bm
	body.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	body.material_override = _get_palette_mat("roof_berry_red", 1)
	body.position = Vector3(0.0, scale_m * 0.46, 0.0)
	vis_wrap.add_child(body)

	var stem := MeshInstance3D.new()
	var sm := BoxMesh.new()
	sm.size = Vector3(scale_m * 0.22, scale_m * 0.34, scale_m * 0.22)
	stem.mesh = sm
	stem.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	stem.material_override = _get_palette_mat("wood_dark", 1)
	stem.position = Vector3(0.0, scale_m * 1.0, 0.0)
	vis_wrap.add_child(stem)

	var leaf := MeshInstance3D.new()
	var lm := BoxMesh.new()
	lm.size = Vector3(scale_m * 0.42, scale_m * 0.14, scale_m * 0.26)
	leaf.mesh = lm
	leaf.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	leaf.material_override = _get_palette_mat("foliage_meadow", 0)
	leaf.position = Vector3(scale_m * 0.22, scale_m * 0.98, 0.0)
	leaf.rotation_degrees = Vector3(0.0, 18.0, -16.0)
	vis_wrap.add_child(leaf)

	if pickable_ground:
		# Soft warm ground highlight halo so fallen apples read instantly against grass
		var halo := MeshInstance3D.new()
		halo.name = "FallenFruitHalo"
		var hm := BoxMesh.new()
		hm.size = Vector3(scale_m * 1.48, 0.025, scale_m * 1.48)
		halo.mesh = hm
		halo.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var hmat := StandardMaterial3D.new()
		hmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		hmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		hmat.albedo_color = Color(1.0, 0.94, 0.76, 0.42)
		halo.material_override = hmat
		halo.position = Vector3(0.0, 0.018, 0.0)
		root.add_child(halo)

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

	# Smooth organic tapered streamline fish shadow (zero sharp BoxMesh rectangles!)
	var pts := [
		Vector2(0.0, length_m * 0.56),
		Vector2(length_m * 0.16, length_m * 0.40),
		Vector2(length_m * 0.22, length_m * 0.14),
		Vector2(length_m * 0.14, -length_m * 0.16),
		Vector2(length_m * 0.06, -length_m * 0.42),
		Vector2(length_m * 0.22, -length_m * 0.68),
		Vector2(0.0, -length_m * 0.54),
		Vector2(-length_m * 0.22, -length_m * 0.68),
		Vector2(-length_m * 0.06, -length_m * 0.42),
		Vector2(-length_m * 0.14, -length_m * 0.16),
		Vector2(-length_m * 0.22, length_m * 0.14),
		Vector2(-length_m * 0.16, length_m * 0.40),
	]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var n := pts.size()
	for i in range(n):
		var a: Vector2 = pts[i] as Vector2
		var b: Vector2 = pts[(i + 1) % n] as Vector2
		st.set_normal(Vector3.UP)
		st.add_vertex(Vector3(0.0, 0.03, 0.0))
		st.add_vertex(Vector3(b.x, 0.03, b.y))
		st.add_vertex(Vector3(a.x, 0.03, a.y))
	var body := MeshInstance3D.new()
	body.mesh = st.commit()
	body.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	body.material_override = _mat_water_shadow
	vis.add_child(body)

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


func _sync_stocked_fish() -> void:
	_clear_children(_stocked_fish_root)
	_stocked_swim_agents.clear()
	if scene_loader == null or game == null or runtime == null or runtime.fishing == null:
		return
	if scene_loader.is_indoor_scene:
		return
	var tg = game.get("terrain_grid")
	if tg == null or not bool(tg.get("is_active")):
		return
	var sc_path: String = scene_loader.current_scene_path
	var entries: Array[Dictionary] = []
	if sc_path.begins_with("guest://"):
		if runtime.get("active_guest_owner_meta") is Dictionary:
			var raw_gf: Variant = (runtime.get("active_guest_owner_meta") as Dictionary).get("stocked_fish", [])
			if raw_gf is Array:
				for gfv in (raw_gf as Array):
					if gfv is Dictionary:
						entries.append(gfv as Dictionary)
	else:
		entries = runtime.fishing.get_stocked_fish_in_scene(sc_path)
	var cell_sz: float = maxf(0.5, float(tg.get("cell_size_m")))
	for idx in range(entries.size()):
		var entry: Dictionary = entries[idx]
		var wc_v: Variant = entry.get("water_cell", Vector2i.ZERO)
		var wc: Vector2i = wc_v if wc_v is Vector2i else Vector2i.ZERO
		if wc_v is Array and (wc_v as Array).size() >= 2:
			wc = Vector2i(int((wc_v as Array)[0]), int((wc_v as Array)[1]))
		if not tg.is_in_bounds(wc.x, wc.y) or not tg.is_water(wc.x, wc.y):
			continue
		var ctr: Vector3 = tg.cell_center_world(wc.x, wc.y)
		var wy: float = tg.tier_y(int(tg.get_level(wc.x, wc.y))) - ValleyTerrainGrid.WATER_DROP
		var spec: Dictionary = entry.get("specimen", {}) as Dictionary if entry.get("specimen", null) is Dictionary else {}
		var len_m: float = clampf(float(spec.get("length_mm", 220)) / 700.0, 0.24, 0.48)
		var sid: String = String(spec.get("species_id", "")).to_lower()
		var pvar: String = String(spec.get("pattern_variant", "")).to_lower()
		var ramp_s: String = "fabric_teal"
		if "albin" in pvar or "moon" in pvar or "white" in pvar:
			ramp_s = "fabric_cream"
		elif "melan" in pvar or "ink" in pvar or "black" in pvar or "shadow" in pvar:
			ramp_s = "iron_dark"
		elif "star" in pvar or "indigo" in pvar or "night" in pvar:
			ramp_s = "fabric_navy"
		elif "gold" in pvar or "gold" in sid or ("koi" in sid and pvar in ["", "default", "common"]):
			ramp_s = "brass_gold"
		elif "carp" in sid or "salmon" in sid or "trout" in sid or "coral" in pvar or "red" in pvar:
			ramp_s = "fabric_coral"
		elif bool(spec.get("is_rare_variant", false)):
			ramp_s = "brass_gold"
		var sf_node: Node3D = _build_stocked_fish_node(String(entry.get("item_id", str(idx))), len_m, ramp_s)
		sf_node.position = Vector3(ctr.x, wy - 0.035, ctr.z)
		_stocked_fish_root.add_child(sf_node)
		_stocked_swim_agents.append({
			"node": sf_node,
			"radius": minf(cell_sz * 0.34, 0.68),
			"phase": float(idx) * 1.9 + 0.4,
			"speed": 1.05 + float(idx % 3) * 0.22,
		})


func _build_stocked_fish_node(item_id: String, length_m: float, ramp_name: String) -> Node3D:
	var root := Node3D.new()
	root.name = "StockedFish_" + item_id
	var vis := Node3D.new()
	vis.name = "StockedVisual"
	root.add_child(vis)

	var body := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(length_m * 0.46, 0.11, length_m)
	body.mesh = bm
	body.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	body.material_override = _get_palette_mat(ramp_name, 0)
	vis.add_child(body)

	var belly := MeshInstance3D.new()
	var blm := BoxMesh.new()
	blm.size = Vector3(length_m * 0.40, 0.05, length_m * 0.78)
	belly.mesh = blm
	belly.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	belly.material_override = _get_palette_mat("wall_cream", 0)
	belly.position = Vector3(0.0, -0.04, 0.02)
	vis.add_child(belly)

	var tail := MeshInstance3D.new()
	tail.name = "TailFin"
	var tm := BoxMesh.new()
	tm.size = Vector3(length_m * 0.54, 0.09, length_m * 0.36)
	tail.mesh = tm
	tail.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	tail.material_override = _get_palette_mat(ramp_name, 1)
	tail.position = Vector3(0.0, 0.01, -length_m * 0.62)
	vis.add_child(tail)
	return root


func _sync_garden_plants() -> void:
	_clear_children(_garden_root)
	_ripe_sparkles.clear()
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
			var pid_s: String = String(pl.get("plant_id", ""))
			var req_g: int = maxi(1, int(pdef.get("growth_days", 3)))
			var done_g: int = int(pl.get("growth_days", 0))
			var prog: float = clampf(float(done_g) / float(req_g), 0.0, 1.0)
			var can_h: bool = (not pid_s.is_empty()) and bool(runtime.garden.can_harvest(pid_s, false).get("ok", false))
			var ready: bool = can_h or int(pl.get("yield_remaining", 0)) > 0 or prog >= 1.0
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

	if prog < 0.35 and not ready:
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
	elif prog < 0.70 and not ready:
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
		# Mature / budding / flowering / fruiting with bespoke recognizable silhouettes per species!
		var sid_p: String = String(pl.get("species_id", pdef.get("id", ""))).strip_edges().to_lower()
		if sid_p == "carrot" or sid_p == "radish":
			# Bright tapered root shoulder poking above soil + feathered green frond plume
			var root_r: String = "roof_terracotta" if sid_p == "carrot" else "wall_blush"
			var bulb := MeshInstance3D.new()
			var bbm := BoxMesh.new()
			bbm.size = Vector3(0.20, 0.16 if ready else 0.10, 0.20)
			bulb.mesh = bbm
			bulb.material_override = _get_palette_mat(root_r, 0 if ready else 1)
			bulb.position = Vector3(0.0, 0.10, 0.0)
			root.add_child(bulb)
			for f_ang in [-28.0, 0.0, 28.0]:
				var frond := MeshInstance3D.new()
				var fm := BoxMesh.new()
				fm.size = Vector3(0.11, 0.30, 0.08)
				frond.mesh = fm
				frond.material_override = _get_palette_mat(leaf_ramp, 0)
				frond.position = Vector3(sin(deg_to_rad(f_ang)) * 0.09, 0.28, cos(deg_to_rad(f_ang)) * 0.04)
				frond.rotation_degrees = Vector3(12.0, f_ang, -f_ang * 0.9)
				root.add_child(frond)
		elif sid_p == "strawberry":
			# Low spreading rosette leaves + plump hanging ruby-red berries + white blossom dot
			for l_off in [Vector3(-0.12, 0.11, 0.05), Vector3(0.12, 0.12, -0.04), Vector3(0.0, 0.15, 0.09)]:
				var l_mi := MeshInstance3D.new()
				var l_bm := BoxMesh.new()
				l_bm.size = Vector3(0.20, 0.09, 0.18)
				l_mi.mesh = l_bm
				l_mi.material_override = _get_palette_mat(leaf_ramp, 0)
				l_mi.position = l_off
				root.add_child(l_mi)
			if ready:
				for b_off in [Vector3(-0.11, 0.15, 0.14), Vector3(0.12, 0.17, 0.10), Vector3(0.02, 0.21, -0.10)]:
					var berry := MeshInstance3D.new()
					var brm := BoxMesh.new()
					brm.size = Vector3(0.13, 0.14, 0.13)
					berry.mesh = brm
					berry.material_override = _get_palette_mat("roof_berry_red", 1)
					berry.position = b_off
					root.add_child(berry)
			else:
				var sb_fl := MeshInstance3D.new()
				var sbm := BoxMesh.new()
				sbm.size = Vector3(0.10, 0.08, 0.10)
				sb_fl.mesh = sbm
				sb_fl.material_override = _get_palette_mat("wall_cream", 0)
				sb_fl.position = Vector3(0.04, 0.23, 0.05)
				root.add_child(sb_fl)
		elif sid_p == "tomato":
			# Tall wooden trellis stake + leafy vine + bright coral-red tomato clusters
			var stake := MeshInstance3D.new()
			var skm := BoxMesh.new()
			skm.size = Vector3(0.06, 0.56, 0.06)
			stake.mesh = skm
			stake.material_override = _get_palette_mat("wood_dark", 1)
			stake.position = Vector3(-0.04, 0.28, -0.04)
			root.add_child(stake)
			var vine := MeshInstance3D.new()
			var vnm := BoxMesh.new()
			vnm.size = Vector3(0.28, 0.34, 0.26)
			vine.mesh = vnm
			vine.material_override = _get_palette_mat(leaf_ramp, 0)
			vine.position = Vector3(0.02, 0.30, 0.02)
			root.add_child(vine)
			if ready:
				for t_off in [Vector3(0.12, 0.38, 0.11), Vector3(-0.10, 0.26, 0.12), Vector3(0.06, 0.48, -0.04)]:
					var tom := MeshInstance3D.new()
					var tmm := BoxMesh.new()
					tmm.size = Vector3(0.14, 0.14, 0.14)
					tom.mesh = tmm
					tom.material_override = _get_palette_mat("fabric_coral", 0)
					tom.position = t_off
					root.add_child(tom)
		elif cat_s == "flower":
			# Slender leafy stem + radial 4-petal blossom crown around butter-gold stamen
			var f_stem := MeshInstance3D.new()
			var fsm := BoxMesh.new()
			fsm.size = Vector3(0.07, 0.34, 0.07)
			f_stem.mesh = fsm
			f_stem.material_override = _get_palette_mat(leaf_ramp, 1)
			f_stem.position = Vector3(0.0, 0.18, 0.0)
			root.add_child(f_stem)
			var f_leaf := MeshInstance3D.new()
			var flm := BoxMesh.new()
			flm.size = Vector3(0.24, 0.08, 0.14)
			f_leaf.mesh = flm
			f_leaf.material_override = _get_palette_mat(leaf_ramp, 0)
			f_leaf.position = Vector3(0.0, 0.14, 0.0)
			root.add_child(f_leaf)
			var head_y: float = 0.38
			var p_sz: float = 0.12 if ready else 0.08
			for p_off in [Vector3(p_sz * 0.85, 0, 0), Vector3(-p_sz * 0.85, 0, 0), Vector3(0, 0, p_sz * 0.85), Vector3(0, 0, -p_sz * 0.85)]:
				var pet := MeshInstance3D.new()
				var ptm := BoxMesh.new()
				ptm.size = Vector3(p_sz, 0.06, p_sz)
				pet.mesh = ptm
				pet.material_override = _get_palette_mat(flower_ramp, 0)
				pet.position = Vector3(0.0, head_y, 0.0) + p_off
				root.add_child(pet)
			var ctr_fl := MeshInstance3D.new()
			var cfm := BoxMesh.new()
			cfm.size = Vector3(p_sz * 0.9, 0.08, p_sz * 0.9)
			ctr_fl.mesh = cfm
			ctr_fl.material_override = _get_palette_mat("wall_butter", 0)
			ctr_fl.position = Vector3(0.0, head_y + 0.02, 0.0)
			root.add_child(ctr_fl)
		else:
			# Lush tiered herb / leafy crop (mint & custom crops)
			var stem2 := MeshInstance3D.new()
			var stm2 := BoxMesh.new()
			stm2.size = Vector3(0.10, 0.28, 0.10)
			stem2.mesh = stm2
			stem2.material_override = _get_palette_mat(leaf_ramp, 1)
			stem2.position = Vector3(0.0, 0.16, 0.0)
			root.add_child(stem2)
			var bush2 := MeshInstance3D.new()
			var bsm2 := BoxMesh.new()
			bsm2.size = Vector3(0.32, 0.20, 0.32)
			bush2.mesh = bsm2
			bush2.material_override = _get_palette_mat(leaf_ramp, 0)
			bush2.position = Vector3(0.0, 0.27, 0.0)
			root.add_child(bush2)
			if ready:
				var top_l := MeshInstance3D.new()
				var tlm := BoxMesh.new()
				tlm.size = Vector3(0.20, 0.14, 0.20)
				top_l.mesh = tlm
				top_l.material_override = _get_palette_mat("fabric_teal" if sid_p == "herb_mint" else String(pdef.get("palette_ramp", "foliage_meadow")), 0)
				top_l.position = Vector3(0.0, 0.40, 0.0)
				root.add_child(top_l)

		if ready:
			var dew := MeshInstance3D.new()
			dew.name = "RipeDewSparkle"
			var dwm := BoxMesh.new()
			dwm.size = Vector3(0.085, 0.085, 0.085)
			dew.mesh = dwm
			dew.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			dew.material_override = _mat_splash
			dew.position = Vector3(0.10, 0.56, 0.06)
			root.add_child(dew)
			_ripe_sparkles.append(dew)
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
	_sim_t += dt

	_tick_cooking_simmer_fx(dt)
	_tick_tabletop_dish_steam_fx(dt)
	if not _apple_drops.is_empty():
		_tick_apple_drops(dt)
	if not _ceremony_puffs.is_empty():
		_tick_ceremony_puffs(dt)
	_tick_campfire_crackle_sfx(dt)
	if not _ripe_sparkles.is_empty():
		for si in range(_ripe_sparkles.size()):
			var sp_n: Node3D = _ripe_sparkles[si]
			if is_instance_valid(sp_n):
				sp_n.position.y = 0.55 + sin(_sim_t * 2.6 + float(si) * 1.3) * 0.035

	# Resolve active cast bobber target for pond fish shadow stalking
	var stalk_cast: Dictionary = {}
	var stalk_bob_wp := Vector3.ZERO
	var stalk_agent_idx: int = -1
	if runtime != null and runtime.fishing != null and scene_loader != null and not runtime.fishing.casts.is_empty():
		var cur_sc: String = scene_loader.current_scene_path
		for cid_k in runtime.fishing.casts.keys():
			var cd: Dictionary = runtime.fishing.casts[cid_k]
			var c_ph: String = String(cd.get("phase", "ended"))
			if String(cd.get("scene_path", "")) == cur_sc and c_ph in ["waiting", "nibbling", "biting", "reeling", "escaped"]:
				stalk_cast = cd
				stalk_bob_wp = _resolve_cast_water_pos(cd)
				break
		if not stalk_cast.is_empty():
			var best_fd: float = 4.2
			for fi in range(_fish_swim_agents.size()):
				var f_ctr: Vector3 = _fish_swim_agents[fi]["center"]
				var fd: float = Vector2(f_ctr.x - stalk_bob_wp.x, f_ctr.z - stalk_bob_wp.z).length()
				if fd < best_fd:
					best_fd = fd
					stalk_agent_idx = fi

	# 1. Swim pond fish visuals inside stationary cell colliders (with bobber stalking & pecking!)
	for fi in range(_fish_swim_agents.size()):
		var fa: Dictionary = _fish_swim_agents[fi]
		var fn: Node3D = fa.get("node", null) as Node3D
		if fn == null or not is_instance_valid(fn):
			continue
		var vis_n: Node3D = fn.get_node_or_null("FishVisual") as Node3D
		var target_n: Node3D = vis_n if vis_n != null else fn
		if fi == stalk_agent_idx and vis_n != null:
			var c_ph2: String = String(stalk_cast.get("phase", "waiting"))
			var c_el: float = float(stalk_cast.get("phase_elapsed", 0.0))
			var f_ctr2: Vector3 = fa["center"]
			var rel_bob := Vector3(stalk_bob_wp.x - f_ctr2.x, 0.0, stalk_bob_wp.z - f_ctr2.z)
			if rel_bob.length() > 1.85:
				rel_bob = rel_bob.normalized() * 1.85
			var approach_dir: Vector3 = rel_bob.normalized() if rel_bob.length_squared() > 0.002 else Vector3.BACK
			var want_pos := Vector3.ZERO
			var want_yaw: float = atan2(approach_dir.x, approach_dir.z)
			match c_ph2:
				"waiting":
					want_pos = rel_bob - approach_dir * 0.42 + Vector3(sin(_sim_t * 2.2) * 0.08, 0.0, cos(_sim_t * 1.8) * 0.08)
				"nibbling":
					var peck: float = 0.14 + 0.18 * (1.0 - absf(sin(c_el * 12.0)))
					want_pos = rel_bob - approach_dir * peck
				"biting", "reeling":
					want_pos = rel_bob - approach_dir * 0.08
					want_yaw += sin(_sim_t * 26.0) * 0.28
				"escaped":
					want_pos = -approach_dir * minf(0.85, 0.25 + c_el * 1.4)
					want_yaw = atan2(-approach_dir.x, -approach_dir.z)
			vis_n.position = vis_n.position.lerp(want_pos, clampf(dt * 8.5, 0.0, 1.0))
			target_n.rotation.y = lerp_angle(target_n.rotation.y, want_yaw, clampf(dt * 11.0, 0.0, 1.0))
			continue

		var ph: float = float(fa["phase"]) + dt * float(fa["speed"])
		fa["phase"] = ph
		var r: float = float(fa["radius"])
		var lx: float = cos(ph) * r
		var lz: float = sin(ph * 1.4) * r * 0.72
		var dx: float = -sin(ph) * r
		var dz: float = cos(ph * 1.4) * r * 0.72 * 1.4
		if vis_n != null:
			vis_n.position = vis_n.position.lerp(Vector3(lx, 0.0, lz), clampf(dt * 5.0, 0.0, 1.0))
		else:
			var ctr: Vector3 = fa["center"]
			fn.position = Vector3(ctr.x + lx, ctr.y, ctr.z + lz)
		if absf(dx) + absf(dz) > 0.001:
			target_n.rotation.y = atan2(dx, dz)

	# 1b. Swim stocked colorful pond fish
	for sa in _stocked_swim_agents:
		var sfn: Node3D = sa.get("node", null) as Node3D
		if sfn == null or not is_instance_valid(sfn):
			continue
		var svis: Node3D = sfn.get_node_or_null("StockedVisual") as Node3D
		if svis == null:
			continue
		var sph: float = float(sa["phase"]) + dt * float(sa["speed"])
		sa["phase"] = sph
		var sr: float = float(sa["radius"])
		var slx: float = sin(sph) * sr
		var slz: float = sin(sph * 2.0) * sr * 0.56
		var sdx: float = cos(sph) * sr
		var sdz: float = cos(sph * 2.0) * sr * 1.12
		svis.position = Vector3(slx, sin(sph * 3.0) * 0.015, slz)
		if absf(sdx) + absf(sdz) > 0.001:
			svis.rotation.y = atan2(sdx, sdz)
		var stail: Node3D = svis.get_node_or_null("TailFin") as Node3D
		if stail != null:
			stail.rotation.y = sin(sph * 9.0) * 0.28

	# 2. Tree shake wobble (fast skip when idle)
	if not _tree_shakes.is_empty():
		_tick_tree_shakes(dt)
	# 2b. Mailbox unread red flag gentle sea breeze
	if not _mailbox_flag_rig.is_empty() and bool(_mailbox_flag_rig.get("raised", false)):
		var flag_pv: Node3D = _mailbox_flag_rig.get("pivot", null) as Node3D
		if flag_pv != null and is_instance_valid(flag_pv):
			var f_tw: Variant = _mailbox_flag_rig.get("tween", null)
			if not (f_tw is Tween and is_instance_valid(f_tw) and (f_tw as Tween).is_running()):
				flag_pv.rotation_degrees.x = sin(_sim_t * 2.4) * 5.5 + sin(_sim_t * 5.1) * 1.8
				flag_pv.rotation_degrees.z = -3.0 + sin(_sim_t * 1.9 + 0.8) * 3.2
	if (runtime != null and runtime.fishing != null and not runtime.fishing.casts.is_empty()) or not _bobber_rigs.is_empty():
		_sync_fishing_bobbers(dt)


func _tick_tree_shakes(dt: float) -> void:
	var done_shakes: Array[String] = []
	for uid in _tree_shakes.keys():
		var rec: Dictionary = _tree_shakes[uid]
		var raw_n: Variant = rec.get("node", null)
		if raw_n == null or not is_instance_valid(raw_n) or not (raw_n is Node3D):
			done_shakes.append(String(uid))
			continue
		var tnode: Node3D = raw_n as Node3D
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
				if act.has_method("get_fishing_rod_tip_world_pos"):
					return act.get_fishing_rod_tip_world_pos(fallback_wp)
				var dir_to_w: Vector3 = fallback_wp - act.global_position
				dir_to_w.y = 0.0
				var fwd: Vector3 = dir_to_w.normalized() if dir_to_w.length_squared() > 0.01 else Vector3.FORWARD
				return act.global_position + fwd * 1.15 + Vector3(0.0, 1.54, 0.0)
	return fallback_wp + Vector3(1.2, 1.6, -0.8)


func _tick_apple_drops(dt: float) -> void:
	for i in range(_apple_drops.size() - 1, -1, -1):
		var d: Dictionary = _apple_drops[i]
		var wrap: Node3D = d.get("wrap", null) as Node3D
		var puff: Node3D = d.get("puff", null) as Node3D
		if wrap == null or not is_instance_valid(wrap):
			_apple_drops.remove_at(i)
			continue
		var t: float = float(d["t"]) + dt
		var dur: float = maxf(0.1, float(d["dur"]))
		d["t"] = t
		var prog: float = clampf(t / dur, 0.0, 1.0)
		var start_off: Vector3 = d["start_off"]
		if prog >= 1.0:
			wrap.position = Vector3.ZERO
			if puff != null and is_instance_valid(puff):
				puff.queue_free()
			_apple_drops.remove_at(i)
			continue
		if prog < 0.56:
			var f_t: float = prog / 0.56
			var xz_off: Vector3 = Vector3(start_off.x, 0.0, start_off.z) * (1.0 - f_t)
			var y_off: float = maxf(0.4, start_off.y) * (1.0 - f_t * f_t)
			wrap.position = Vector3(xz_off.x, y_off, xz_off.z)
		elif prog < 0.82:
			var b1_t: float = (prog - 0.56) / 0.26
			wrap.position = Vector3(0.0, sin(b1_t * PI) * 0.34, 0.0)
			if puff != null and is_instance_valid(puff):
				puff.visible = true
				puff.scale = Vector3.ONE * (1.0 + b1_t * 0.75)
				puff.position.y = b1_t * 0.14
		else:
			var b2_t: float = (prog - 0.82) / 0.18
			wrap.position = Vector3(0.0, sin(b2_t * PI) * 0.11, 0.0)
			if puff != null and is_instance_valid(puff):
				puff.visible = false
		_apple_drops[i] = d


func _tick_tabletop_dish_steam_fx(dt: float) -> void:
	if _table_steam_root == null or scene_loader == null or runtime == null or runtime.world_session == null:
		return
	var ledger = runtime.world_session.item_ledger
	if ledger == null:
		return
	var cur_sc: String = scene_loader.current_scene_path
	var active_hot_items: Dictionary = {}
	for iid_k in ledger.items.keys():
		var it: Dictionary = ledger.items[iid_k]
		var ikind: String = String(it.get("kind", "")).to_lower()
		if not (ikind in ["food", "tea", "dish", "drink"]):
			continue
		var loc: Dictionary = it.get("location", {}) if it.get("location", null) is Dictionary else {}
		if String(loc.get("kind", "")) != "world_surface" or String(loc.get("scene_path", "")) != cur_sc:
			continue
		var st: Dictionary = it.get("state", {}) if it.get("state", null) is Dictionary else {}
		var temp_c: float = float(st.get("temp_c", 20.0))
		var servings: int = int(st.get("servings_left", st.get("servings_remaining", 1)))
		if temp_c >= 45.0 and servings > 0:
			active_hot_items[String(iid_k)] = temp_c

	for iid_s in active_hot_items.keys():
		var rec_it: Dictionary = scene_loader.find_record_by_item_id(String(iid_s))
		if rec_it.is_empty() or not is_instance_valid(rec_it.get("node", null)):
			continue
		var d_node: Node3D = rec_it["node"] as Node3D
		if not _table_steam_rigs.has(iid_s):
			var s_root := Node3D.new()
			s_root.name = "TableDishSteam_" + String(iid_s)
			var puffs: Array[MeshInstance3D] = []
			for pi in range(2):
				var p_mi := MeshInstance3D.new()
				var pm := BoxMesh.new()
				pm.size = Vector3(0.10, 0.09, 0.10)
				p_mi.mesh = pm
				p_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				p_mi.material_override = _mat_splash
				s_root.add_child(p_mi)
				puffs.append(p_mi)
			_table_steam_root.add_child(s_root)
			_table_steam_rigs[iid_s] = {"root": s_root, "puffs": puffs, "t": float(absi(String(iid_s).hash()) % 10) * 0.17}
		var s_rig: Dictionary = _table_steam_rigs[iid_s]
		var sr_node: Node3D = s_rig["root"] as Node3D
		sr_node.global_position = d_node.global_position + Vector3(0.0, 0.16, 0.0)
		var nt: float = float(s_rig["t"]) + dt
		s_rig["t"] = nt
		var hot_ratio: float = clampf((float(active_hot_items[iid_s]) - 45.0) / 40.0, 0.35, 1.0)
		var sp_arr: Array = s_rig["puffs"] as Array
		for pi2 in range(sp_arr.size()):
			var p_mi2: MeshInstance3D = sp_arr[pi2] as MeshInstance3D
			var cyc: float = fposmod(nt * 0.72 + float(pi2) * 0.5, 1.0)
			p_mi2.position = Vector3(sin(nt * 2.1 + float(pi2) * 2.6) * 0.07, 0.08 + cyc * 0.52, cos(nt * 1.7 + float(pi2)) * 0.05)
			p_mi2.scale = Vector3.ONE * maxf(0.14, sin(cyc * PI) * hot_ratio)

	var stale_hot: Array[String] = []
	for ex_id in _table_steam_rigs.keys():
		if not active_hot_items.has(ex_id):
			stale_hot.append(String(ex_id))
	for sh_id in stale_hot:
		var old_sr: Dictionary = _table_steam_rigs[sh_id]
		if is_instance_valid(old_sr.get("root", null)):
			(old_sr["root"] as Node3D).queue_free()
		_table_steam_rigs.erase(sh_id)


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


func spawn_cottage_inauguration_fx(tent_origin: Vector3) -> void:
	if _cooking_fx_root == null:
		return
	# 1. Warm timber sawdust & plinth dust puffs bursting around cottage base
	var base_offsets: Array[Vector3] = [
		Vector3(-2.1, 0.18, 1.6), Vector3(0.0, 0.16, 1.85), Vector3(2.1, 0.18, 1.6),
		Vector3(-2.3, 0.22, -0.4), Vector3(2.3, 0.22, -0.4),
		Vector3(-1.3, 0.20, 1.75), Vector3(1.3, 0.20, 1.75),
	]
	for i in range(base_offsets.size()):
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		var s: float = 0.24 if (i % 2 == 0) else 0.18
		bm.size = Vector3(s, s * 0.85, s)
		mi.mesh = bm
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.material_override = _get_palette_mat("wall_cream" if (i % 2 == 0) else "wall_butter", 0)
		mi.position = tent_origin + base_offsets[i]
		_cooking_fx_root.add_child(mi)
		var out_dir: Vector3 = Vector3(base_offsets[i].x, 0.0, base_offsets[i].z).normalized()
		_ceremony_puffs.append({
			"node": mi,
			"vel": Vector3(out_dir.x * 0.65, 0.55 + float(i % 3) * 0.14, out_dir.z * 0.65),
			"t": 0.0,
			"dur": 0.95 + float(i % 2) * 0.22,
			"base_scale": 1.0,
		})
	# 2. 4 curling hearth chimney smoke puffs drifting gently upward
	var chim_pos: Vector3 = tent_origin + Vector3(-1.45, 5.75, -0.45)
	for ci in range(4):
		var smi := MeshInstance3D.new()
		var sbm := BoxMesh.new()
		sbm.size = Vector3(0.32, 0.26, 0.32)
		smi.mesh = sbm
		smi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		smi.material_override = _mat_splash
		smi.position = chim_pos + Vector3(float(ci) * 0.08, float(ci) * 0.22, 0.0)
		_cooking_fx_root.add_child(smi)
		_ceremony_puffs.append({
			"node": smi,
			"vel": Vector3(0.24 + float(ci) * 0.04, 0.72, -0.10),
			"t": -float(ci) * 0.28,
			"dur": 2.25,
			"base_scale": 1.15,
		})


func _tick_ceremony_puffs(dt: float) -> void:
	for i in range(_ceremony_puffs.size() - 1, -1, -1):
		var p: Dictionary = _ceremony_puffs[i]
		var raw_n: Variant = p.get("node", null)
		if raw_n == null or not is_instance_valid(raw_n):
			_ceremony_puffs.remove_at(i)
			continue
		var n: Node3D = raw_n as Node3D
		var nt: float = float(p["t"]) + dt
		p["t"] = nt
		var dur: float = maxf(0.1, float(p["dur"]))
		if nt < 0.0:
			n.visible = false
			_ceremony_puffs[i] = p
			continue
		n.visible = true
		if nt >= dur:
			n.queue_free()
			_ceremony_puffs.remove_at(i)
			continue
		var u: float = nt / dur
		var vel: Vector3 = p["vel"] as Vector3
		n.position += vel * dt * (1.0 - u * 0.45)
		var sc: float = maxf(0.08, sin(u * PI) * float(p["base_scale"]))
		n.scale = Vector3.ONE * sc
		_ceremony_puffs[i] = p


func _tick_campfire_crackle_sfx(dt: float) -> void:
	if DisplayServer.get_name() == "headless" or scene_loader == null or game == null:
		return
	_campfire_crackle_cd -= dt
	if _campfire_crackle_cd > 0.0:
		return
	_campfire_crackle_cd = 1.65 + fposmod(sin(_sim_t * 3.7) * 43.0, 1.55)
	var cam_t: Vector3 = game.get("cam_target_pos") if game.get("cam_target_pos") is Vector3 else Vector3.ZERO
	for rec in scene_loader.spawned_records:
		if not (rec is Dictionary):
			continue
		var d: Dictionary = rec.get("data", {}) if rec.get("data", null) is Dictionary else {}
		var bid: String = String(d.get("id", "")).to_lower()
		if not ("campfire" in bid or "fireplace" in bid or "hearth" in bid):
			continue
		var n: Variant = rec.get("node", null)
		if n is Node3D and is_instance_valid(n):
			var dist: float = (n as Node3D).global_position.distance_to(cam_t)
			if dist <= 12.0:
				var atten_db: float = clampf(-4.0 - dist * 0.75, -13.0, -4.0)
				ToyboxSfx.play("campfire_crackle", game, 0.10, atten_db)
				return


func _sample_ground_y(wx: float, wz: float, fallback_y: float = 0.0) -> float:
	if game != null and game.get("terrain_grid") != null:
		var tg = game.get("terrain_grid")
		if bool(tg.get("is_active")) and tg.has_method("get_surface_height_at"):
			return float(tg.call("get_surface_height_at", wx, wz))
	return fallback_y
