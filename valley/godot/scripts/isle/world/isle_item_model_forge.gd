extends RefCounted
class_name IsleItemModelForge
## Unified procedural 3D item model factory for MaiValley ACNH.
## Builds unmistakable, sculpted 3D low-poly models for EVERY item ID (fruits, gatherables,
## minerals, 6 distinct seashells, Bell bags, camping gear, 8 distinct tools, furniture, critters).
## Shared identically by BOTH IsleWorldProps (live 3D world) AND IsleItemThumbBaker (real 3D pocket icons!).

const Closet = preload("res://scripts/isle/player/isle_closet.gd")
const IsleContentDBScript = preload("res://scripts/isle/core/isle_content_db.gd")
const IsleBugGeneratorScript = preload("res://scripts/isle/world/isle_bug_generator.gd")
const IsleCritter3DSculptScript = preload("res://scripts/isle/world/isle_critter_3d_sculpt.gd")
const IslePlant3DScript = preload("res://scripts/isle/world/isle_plant_3d.gd")
const IsleVoxelToolForgeScript = preload("res://scripts/isle/world/isle_voxel_tool_forge.gd")
static func _prop_forge(): return load("res://scripts/valley_prop_forge.gd")
static func _critter_sprite_forge(): return load("res://scripts/isle/world/isle_critter_sprite_forge.gd")
static func _bug_3d(): return load("res://scripts/isle/world/isle_critter_bug_3d.gd")
static func _sea_3d(): return load("res://scripts/isle/world/isle_critter_sea_3d.gd")
static func _seasonal_forge(): return load("res://scripts/isle/world/isle_seasonal_model_forge.gd")


static func resolve_handheld_prop_id(item_id: String, db: IsleContentDBScript = null) -> String:
	if db != null and db.has_item(item_id):
		var pid := String(db.get_item(item_id).get("prop_id", "")).strip_edges()
		if not pid.is_empty():
			return pid
	match item_id:
		"tool_flimsy_rod": return "fishing_rod_flimsy"
		"tool_rod": return "fishing_rod"
		"tool_golden_rod": return "fishing_rod_golden"
		"tool_flimsy_net": return "bug_net_flimsy"
		"tool_net": return "bug_net"
		"tool_golden_net": return "bug_net_golden"
		"tool_flimsy_axe": return "camp_axe_flimsy"
		"tool_stone_axe": return "camp_axe_stone"
		"tool_iron_axe": return "camp_axe_iron"
		"tool_golden_axe": return "camp_axe_golden"
		"tool_flimsy_shovel": return "shovel_flimsy"
		"tool_shovel": return "shovel"
		"tool_golden_shovel": return "shovel_golden"
		"tool_flimsy_watering_can": return "watering_can_flimsy"
		"tool_watering_can": return "watering_can"
		"tool_golden_watering_can": return "watering_can_golden"
		"tool_slingshot": return "slingshot"
		"tool_golden_slingshot": return "slingshot_golden"
		"tool_vault_pole": return "vault_pole"
		"tool_ladder": return "ladder"
		"tool_star_wand": return "star_wand"
		"item_spring_lantern_hand": return "spring_lantern_hand"
		"item_glow_lightstick": return "glow_lightstick"
		"toy_pinwheel": return "pinwheel"
		"toy_uchiwa_fan": return "uchiwa_fan"
		"item_magic_gift_sack": return "gift_sack"
	return ""


static func tool_paint_ramp_for_variant(variant: String) -> String:
	match variant.strip_edges().to_lower():
		"natural": return "wood_oak"
		"walnut": return "wood_dark"
		"cream": return "fabric_cream"
		"mint": return "fabric_teal"
		"coral": return "fabric_coral"
		"navy": return "fabric_navy"
	return ""


static func _palette_remap_for_custom_variant(variant: String) -> Dictionary:
	match variant.strip_edges().to_lower():
		"natural": return {"wood_cedar": "wood_oak"}
		"walnut": return {"wood_oak": "wood_dark", "wood_cedar": "wood_dark"}
		"cream": return {"fabric_coral": "fabric_cream", "fabric_teal": "wall_cream", "wood_oak": "wall_cream"}
		"mint": return {"fabric_coral": "fabric_teal", "fabric_ochre": "wall_sage", "wood_oak": "wall_sage"}
		"coral": return {"fabric_teal": "fabric_coral", "fabric_navy": "fabric_coral", "wall_cream": "fabric_coral"}
		"navy": return {"fabric_coral": "fabric_navy", "fabric_teal": "fabric_navy", "fabric_ochre": "fabric_navy"}
	return {}


const HOT_STEAM_DISH_IDS: Array[String] = [
	"dish_carrot_potage",
	"dish_veggie_curry",
	"dish_tomato_pasta",
	"dish_seafood_ajillo",
	"dish_baked_potato",
	"dish_pumpkin_pie",
	"dish_veggie_quiche",
	"dish_sugarcane_pancakes",
	"dish_pine_mushroom_potage",
	"dish_grilled_lake_trout",
	"dish_acorn_herb_tea",
	"furn_harvest_casserole",
	"furn_nye_noodles",
	"furn_spring_dumpling_platter",
]

const CURATED_CATALOG_UPGRADES := {
	# Rugs (replaces broken in_rug_woven & flat BoxMesh rugs with real woven .glb rugs!)
	"rug_amber_check": {"bid": "in_rug_parlor_large", "var": "ochre_gold"},
	"rug_garden_botanical": {"bid": "in_rug_sage_large", "var": "lavender"},
	"rug_harbor_mosaic": {"bid": "in_rug_parlor_large", "var": "ocean_navy"},
	"rug_welcome_stripe": {"bid": "in_doormat_woven", "var": "teal_stripe"},
	"rug_woven_kilim": {"bid": "in_rug_oatmeal_bed", "var": "terracotta_trim"},

	# Cooked dishes & ingredients (.glb dish plates + flour sacks; hot dishes also receive steam wisps!)
	"dish_carrot_potage": {"bid": "prop_dish_carrot_soup", "var": "default", "steam_y": 0.34},
	"dish_fruit_tart": {"bid": "prop_dish_apple_tart", "var": "default"},
	"dish_veggie_curry": {"bid": "prop_dish_harvest_stew", "var": "default", "steam_y": 0.34},
	"dish_tomato_pasta": {"bid": "prop_dish_harvest_stew", "var": "default", "remap": {"fabric_ochre": "fabric_coral"}, "steam_y": 0.34},
	"dish_pumpkin_pie": {"bid": "prop_dish_apple_tart", "var": "default", "remap": {"fabric_coral": "fabric_ochre"}, "steam_y": 0.30},
	"dish_veggie_quiche": {"bid": "prop_dish_apple_tart", "var": "default", "remap": {"fabric_coral": "wall_sage"}, "steam_y": 0.30},
	"dish_sugarcane_pancakes": {"bid": "prop_dish_strawberry_toast", "var": "default", "steam_y": 0.30},
	"dish_coconut_cookies": {"bid": "prop_bread_basket", "var": "default"},
	"dish_coffee_shortbread": {"bid": "prop_espresso_cake_stand", "var": "default"},
	"dish_apple_jam": {"bid": "prop_tea_tin", "var": "default", "remap": {"fabric_teal": "fabric_coral"}},
	"dish_peach_jelly": {"bid": "prop_dish_herb_tea", "var": "default"},
	"dish_pine_mushroom_potage": {"bid": "prop_dish_carrot_soup", "var": "default", "remap": {"fabric_coral": "wood_oak", "fabric_ochre": "wall_cream"}, "steam_y": 0.34},
	"dish_wild_berry_tart": {"bid": "prop_dish_apple_tart", "var": "default", "remap": {"fabric_coral": "fabric_navy"}},
	"dish_grilled_lake_trout": {"bid": "prop_dish_baked_carp", "var": "default", "remap": {"fabric_teal": "wood_cedar"}, "steam_y": 0.34},
	"dish_acorn_herb_tea": {"bid": "prop_dish_herb_tea", "var": "default", "remap": {"wall_sage": "wood_oak"}, "steam_y": 0.32},
	"food_flour": {"bid": "prop_flour_sack", "var": "default"},
	"food_sugar": {"bid": "prop_flour_sack", "var": "default", "remap": {"fabric_ochre": "wall_cream", "wood_oak": "fabric_teal"}},
	"food_brown_sugar": {"bid": "prop_flour_sack", "var": "default", "remap": {"wall_cream": "wood_oak", "fabric_cream": "wood_cedar"}},

	# Crafted furniture upgrades (GLB + 31 builtin_ugc_blueprints!)
	"furn_harvest_feast_table": {"bid": "ugc_long_feast_table", "var": "default"},
	"furn_harvest_chair": {"bid": "in_chair_wood", "var": "walnut"},
	"furn_mermaid_bed": {"bid": "in_bed_wide", "var": "lavender", "remap": {"wood_oak": "wall_cream", "fabric_ochre": "fabric_teal"}},
	"furn_mermaid_vanity": {"bid": "in_vanity_mirror_desk", "var": "lavender_blush"},
	"furn_mermaid_shelf": {"bid": "ugc_arched_curio_alcove", "var": "default", "remap": {"wood_oak": "wall_cream", "fabric_ochre": "fabric_teal"}},
	"furn_pumpkin_throne": {"bid": "in_armchair_coral", "var": "lavender", "remap": {"wood_oak": "wood_dark", "fabric_cream": "fabric_ochre"}},
}


static func instantiate_catalog_block(
	catalog: ValleyCatalog,
	bid: String,
	variant_override: String = "default",
	extra_remap: Dictionary = {}
) -> Node3D:
	if bid.is_empty():
		return null
	if catalog == null:
		# Headless fallback proxy so direct catalog-block calls without a ValleyCatalog never return empty!
		var proxy := Node3D.new()
		proxy.name = "HeadlessProxy_%s" % bid
		proxy.set_meta("headless_fallback", true)
		_add_box(proxy, Vector3(0.0, 0.35, 0.0), Vector3(0.72, 0.70, 0.72), Color("#C8A27A"))
		return proxy
	if not catalog.has_block(bid):
		return null
	var blk := catalog.get_block(bid)
	var use_var := variant_override.strip_edges()
	if use_var.is_empty():
		use_var = "default"
	var remap: Dictionary = catalog.resolve_variant_remap(bid, use_var) if catalog.has_method("resolve_variant_remap") else {}
	if remap.is_empty() and use_var != "default":
		remap = _palette_remap_for_custom_variant(use_var)
	if not extra_remap.is_empty():
		remap = remap.duplicate(true)
		for rk in extra_remap.keys():
			remap[rk] = extra_remap[rk]
	var glass_mode := String(blk.get("glass_mode", "warm"))
	var inst: Node3D = null
	var is_ugc := catalog.is_ugc_procedural(bid)
	if is_ugc:
		var pkg: Dictionary = UgcProceduralAssetBuilder.instantiate_ugc_node(catalog, blk, int(blk.get("default_seed", 101)), {}, remap, false)
		inst = pkg.get("node", null) as Node3D
		if inst != null:
			# P2-04: Instantiate validated declarative_lights / lights metadata into live OmniLight3D nodes!
			var l_arr: Array = pkg.get("lights", []) as Array
			if l_arr.is_empty():
				l_arr = blk.get("declarative_lights", blk.get("lights", [])) as Array
			var has_existing_light := false
			for ch in inst.get_children():
				if ch is OmniLight3D:
					has_existing_light = true; break
			if not has_existing_light:
				for lv in l_arr:
					if lv is Dictionary:
						var ld := lv as Dictionary
						var ol := OmniLight3D.new()
						var lp: Array = ld.get("offset", ld.get("pos", [0.0, 0.9, 0.0])) as Array
						ol.position = Vector3(float(lp[0]) if lp.size() >= 1 else 0.0, float(lp[1]) if lp.size() >= 2 else 0.9, float(lp[2]) if lp.size() >= 3 else 0.0)
						var hex_s := String(ld.get("color", "#FFB866"))
						ol.light_color = Color.html(hex_s) if Color.html_is_valid(hex_s) else Color("#FFB866")
						ol.light_energy = clampf(float(ld.get("energy", 0.55)), 0.15, 1.8)
						ol.omni_range = clampf(float(ld.get("range", 3.4)), 1.2, 6.0)
						ol.omni_attenuation = 1.6
						ol.set_meta("ugc_light", true)
						inst.add_child(ol)
	elif catalog.has_method("is_palette_mesh") and catalog.is_palette_mesh(bid):
		var pm: Mesh = catalog.call("get_cached_palette_mesh", bid) as Mesh if catalog.has_method("get_cached_palette_mesh") else null
		if pm != null:
			inst = Node3D.new()
			inst.name = bid
			var pmi := MeshInstance3D.new()
			pmi.name = "PaletteMesh"
			pmi.mesh = pm
			inst.add_child(pmi)
	else:
		var packed := catalog.get_cached_glb_scene(bid)
		if packed != null:
			inst = packed.instantiate() as Node3D
	if inst != null and not is_ugc:
		ValleySceneLoader.bind_block_materials_with_catalog(catalog, inst, glass_mode, remap, false, false)
		inst.set_meta("_mv_glass_mode", glass_mode)
		inst.set_meta("_mv_remap", remap.duplicate(true))
	return inst


static func _resolve_fish_trophy_glb(fish_key: String) -> String:
	const FISH_GLB_POOL: Array[String] = [
		"fish_amber_koi",
		"fish_frost_char",
		"fish_goldspot_carp",
		"fish_honey_loach",
		"fish_jade_medaka",
		"fish_mist_salmon",
		"fish_moonlight_bass",
		"fish_mossrock_catfish",
		"fish_sakura_ayu",
		"fish_silverline_pike",
		"fish_startail_betta",
		"fish_sunny_crucian",
	]
	var k := fish_key.strip_edges().to_lower()
	if k.find("koi") >= 0 or k.find("goldfish") >= 0:
		return "fish_amber_koi"
	if k.find("char") >= 0 or k.find("trout") >= 0:
		return "fish_frost_char"
	if k.find("carp") >= 0 and k.find("crucian") < 0:
		return "fish_goldspot_carp"
	if k.find("crucian") >= 0 or k.find("dace") >= 0 or k.find("perch") >= 0:
		return "fish_sunny_crucian"
	if k.find("loach") >= 0 or k.find("oarfish") >= 0:
		return "fish_honey_loach"
	if k.find("killifish") >= 0 or k.find("medaka") >= 0:
		return "fish_jade_medaka"
	if k.find("salmon") >= 0 or k.find("stringfish") >= 0:
		return "fish_mist_salmon"
	if k.find("bass") >= 0 or k.find("snapper") >= 0 or k.find("tuna") >= 0 or k.find("coelacanth") >= 0:
		return "fish_moonlight_bass"
	if k.find("catfish") >= 0 or k.find("flounder") >= 0 or k.find("sturgeon") >= 0:
		return "fish_mossrock_catfish"
	if k.find("sweetfish") >= 0 or k.find("ayu") >= 0 or k.find("clownfish") >= 0:
		return "fish_sakura_ayu"
	if k.find("pike") >= 0 or k.find("marlin") >= 0 or k.find("shark") >= 0 or k.find("arapaima") >= 0:
		return "fish_silverline_pike"
	if k.find("betta") >= 0 or k.find("dorado") >= 0 or k.find("butterfly") >= 0:
		return "fish_startail_betta"
	return FISH_GLB_POOL[absi(k.hash()) % FISH_GLB_POOL.size()]


static func _try_build_curated_catalog_upgrade(
	root: Node3D,
	item_id: String,
	catalog: ValleyCatalog,
	variant_override: String
) -> bool:
	if catalog == null:
		return false
	# Special handcrafted catalog composites!
	if item_id == "furn_fishing_rod_stand":
		# Handcrafted cedar fishing rod rack holding 3 upright rods with reels & red-white bobbers + wicker creel!
		_add_m7_petal_box(root, Vector3(0.0, 0.045, 0.0), Vector3(0.84, 0.09, 0.36), Color("#8B5E3C"))
		_add_m7_petal_box(root, Vector3(0.0, 0.095, 0.04), Vector3(0.72, 0.03, 0.22), Color("#A6754B"))
		for sx in [-0.36, 0.36]:
			_add_m7_petal_box(root, Vector3(sx, 0.42, -0.08), Vector3(0.08, 0.72, 0.09), Color("#6E462B"))
		_add_m7_petal_box(root, Vector3(0.0, 0.72, -0.06), Vector3(0.80, 0.08, 0.12), Color("#A6754B"))
		_add_m7_petal_box(root, Vector3(0.0, 0.36, -0.09), Vector3(0.70, 0.05, 0.05), Color("#7A4E30"))
		var rod_specs: Array = [
			[-0.22, Color("#4E8CB8"), Color("#E86050")],
			[0.0, Color("#C69454"), Color("#F2C44E")],
			[0.22, Color("#4FA69A"), Color("#E86050")],
		]
		for rs in rod_specs:
			var rx := float(rs[0])
			var shaft_c := rs[1] as Color
			var bob_c := rs[2] as Color
			# Cork handle at base
			_add_m7_cyl(root, Vector3(rx, 0.21, 0.03), 0.028, 0.030, 0.24, Color("#D8B482"), Vector3(-6.0, 0.0, 0.0), 8)
			# Spinning reel
			_add_m7_cyl(root, Vector3(rx, 0.31, 0.08), 0.046, 0.046, 0.042, Color("#DCE2EC"), Vector3(0.0, 0.0, 90.0), 10, 0.48)
			# Tapered upright fishing rod shaft
			_add_m7_cyl(root, Vector3(rx, 0.68, -0.01), 0.011, 0.022, 0.80, shaft_c, Vector3(-6.0, 0.0, 0.0), 8)
			# Subtle curved rod tip + hanging fishing line & red/white bobber
			_add_m7_cyl(root, Vector3(rx, 1.07, 0.01), 0.008, 0.011, 0.14, Color("#E4D8C4"), Vector3(26.0, 0.0, 0.0), 6)
			_add_m7_cyl(root, Vector3(rx, 0.94, 0.07), 0.005, 0.005, 0.22, Color("#E6EEF2"), Vector3.ZERO, 6)
			_add_m7_sphere_scaled(root, Vector3(rx, 0.82, 0.07), 0.038, Vector3(1.0, 1.05, 1.0), bob_c)
			_add_m7_sphere_scaled(root, Vector3(rx, 0.80, 0.07), 0.032, Vector3(1.02, 0.55, 1.02), Color("#FAF6EC"))
		if catalog.has_block("prop_fish_creel"):
			var creel := instantiate_catalog_block(catalog, "prop_fish_creel", "default")
			if creel != null:
				creel.position = Vector3(0.42, 0.0, 0.14)
				creel.scale = Vector3.ONE * 0.52
				root.add_child(creel)
		return true

	if item_id == "furn_fish_drying_rack" and catalog.has_block("fish_silverline_pike"):
		# Coastal driftwood drying frame with two real sculpted fish .glbs hanging from cross-cord!
		for sx in [-0.48, 0.48]:
			_add_m7_cyl(root, Vector3(sx, 0.56, 0.0), 0.062, 0.068, 1.12, Color("#967452"))
			_add_m7_petal_box(root, Vector3(sx, 0.04, 0.0), Vector3(0.14, 0.08, 0.44), Color("#7D5D40"))
		_add_m7_cyl(root, Vector3(0.0, 1.04, 0.0), 0.055, 0.055, 1.08, Color("#B48D64"), Vector3(0.0, 0.0, 90.0))
		var hang_ids: Array[String] = ["fish_silverline_pike", "fish_sunny_crucian", "fish_amber_koi"]
		for hi in range(3):
			var fb: String = hang_ids[hi]
			if not catalog.has_block(fb):
				continue
			var fnode := instantiate_catalog_block(catalog, fb, "default")
			if fnode != null:
				fnode.position = Vector3(-0.28 + float(hi) * 0.28, 0.72, 0.0)
				fnode.rotation_degrees = Vector3(0.0, 12.0 * float(hi - 1), -86.0)
				fnode.scale = Vector3.ONE * 0.68
				root.add_child(fnode)
		return true

	if item_id == "furn_outdoor_picnic_set" and catalog.has_block("prop_picnic_basket") and catalog.has_block("in_rug_sage_large"):
		var mat_rug := instantiate_catalog_block(catalog, "in_rug_sage_large", "coral_warm", {"fabric_sage": "fabric_coral"})
		if mat_rug != null:
			mat_rug.scale = Vector3(0.66, 1.0, 0.66)
			root.add_child(mat_rug)
		var bsk := instantiate_catalog_block(catalog, "prop_picnic_basket", variant_override)
		if bsk != null:
			bsk.position = Vector3(-0.34, 0.03, -0.18)
			root.add_child(bsk)
		if catalog.has_block("prop_teapot_cups"):
			var tea := instantiate_catalog_block(catalog, "prop_teapot_cups", "default")
			if tea != null:
				tea.position = Vector3(0.28, 0.03, 0.14)
				root.add_child(tea)
		return true

	if not CURATED_CATALOG_UPGRADES.has(item_id):
		return false
	var spec: Dictionary = CURATED_CATALOG_UPGRADES[item_id] as Dictionary
	var bid := String(spec.get("bid", ""))
	if bid.is_empty() or not catalog.has_block(bid):
		return false
	var use_var := variant_override.strip_edges()
	if use_var.is_empty() or use_var == "default":
		use_var = String(spec.get("var", "default"))
	var extra_remap: Dictionary = spec.get("remap", {}) as Dictionary
	var inst := instantiate_catalog_block(catalog, bid, use_var, extra_remap)
	if inst == null:
		return false
	var sc := float(spec.get("scale", 1.0))
	if not is_equal_approx(sc, 1.0):
		inst.scale = Vector3.ONE * sc
	root.add_child(inst)
	if spec.has("steam_y") or HOT_STEAM_DISH_IDS.has(item_id):
		var sy := float(spec.get("steam_y", 0.34))
		_attach_coffee_steam_quads(root, Vector3(0.0, sy, 0.0), 0.88)
	return true


static func build_item_model(item_id: String, db: IsleContentDBScript, catalog: ValleyCatalog = null, variant_override: String = "", item_meta: Dictionary = {}) -> Node3D:
	var root := Node3D.new()
	root.name = "Model_%s" % item_id
	if catalog != null:
		IsleCritter3DSculptScript.register_catalog(catalog)
	var idef: Dictionary = db.get_item(item_id) if db != null else {}

	# 0. Character-adjacent assets (ALL critters: fish/bugs/sea, ALL handheld tools & festival hand props,
	#    and ALL character wearables/hats/clothing/wetsuits) render as crisp 2D always-camera-facing pixel art!
	if _critter_sprite_forge().is_2d_character_asset(item_id, db):
		var hpid := resolve_handheld_prop_id(item_id, db)
		if not hpid.is_empty() and _critter_sprite_forge().is_2d_handheld_prop(hpid):
			var paint_r := tool_paint_ramp_for_variant(variant_override)
			var p2d = _critter_sprite_forge().build_2d_handheld_node(hpid, paint_r, 1)
			if p2d != null:
				root.add_child(p2d)
				root.set_meta("critter_2d_billboard", true)
				if p2d.has_meta("emissive_glow"):
					root.set_meta("emissive_glow", true)
				return root
		var bn2d = _critter_sprite_forge().build_world_billboard_node(item_id, db, variant_override, item_meta, 1.12)
		root.add_child(bn2d)
		root.set_meta("critter_2d_billboard", true)
		return root

	# 0.2 True 3D Voxel Tools & Festival Handhelds (matching VoxelActorRig 1:1 voxel grain!)
	var vox_hpid := resolve_handheld_prop_id(item_id, db)
	if not vox_hpid.is_empty() and IsleVoxelToolForgeScript.has_voxel_tool(vox_hpid):
		var paint_r := tool_paint_ramp_for_variant(variant_override)
		var vtool := IsleVoxelToolForgeScript.build_voxel_tool(vox_hpid, paint_r)
		if vtool != null:
			# Lift above y=0 so ground-dropped or shelf-placed tools sit cleanly on surfaces without clipping!
			var min_y := 0.0
			for ch_mi in vtool.find_children("*", "MeshInstance3D", true, false):
				var mi3 := ch_mi as MeshInstance3D
				if mi3 != null and mi3.mesh != null:
					var cur_n: Node3D = mi3
					var xf_m := Transform3D.IDENTITY
					while cur_n != null and cur_n != vtool:
						xf_m = cur_n.transform * xf_m
						cur_n = cur_n.get_parent() as Node3D
					var a3 := xf_m * mi3.mesh.get_aabb()
					min_y = minf(min_y, a3.position.y)
			vtool.position = Vector3(0.0, maxf(0.02, -min_y + 0.02), 0.0)
			root.add_child(vtool)
			root.set_meta("voxel_tool_3d", true)
			root.set_meta("prop_id", vox_hpid)
			if vtool.has_meta("voxel_tool_mat"):
				root.set_meta("voxel_tool_mat", vtool.get_meta("voxel_tool_mat"))
			if vtool.has_meta("emissive_glow"):
				root.set_meta("emissive_glow", true)
			return root

	# 0.5 Non-fish creatures (all 30 bugs & all 32 sea creatures) -> Procedural 3D sculpted ArrayMesh models!
	var cat_s := db.get_item_category(item_id) if db != null else ""
	if cat_s == "bug" or item_id.begins_with("bug_"):
		var bdef := db.get_bug(item_id) if db != null else {}
		var b3d = _bug_3d().build_bug_node(item_id, bdef, catalog, true)
		root.add_child(b3d)
		root.set_meta("critter_3d", true)
		root.set_meta("live_bug_3d", b3d)
		return root
	if cat_s == "sea" or item_id.begins_with("sea_"):
		var sdef := db.get_sea_creature(item_id) if db != null else {}
		var s3d = _sea_3d().build_sea_node(item_id, sdef, catalog, true)
		root.add_child(s3d)
		root.set_meta("critter_3d", true)
		root.set_meta("live_sea_3d", s3d)
		return root

	# 1. Legacy non-2D handheld props (if any) route through ValleyPropForge.
	if item_id.begins_with("tool_") and item_id != "tool_star_wand" and catalog != null:
		var hpid := resolve_handheld_prop_id(item_id, db)
		if not hpid.is_empty():
			var paint_r := tool_paint_ramp_for_variant(variant_override)
			var prop_n = _prop_forge().build_handheld_prop_node(catalog, hpid, "fabric_coral", 1, paint_r)
			if prop_n != null:
				prop_n.scale = Vector3.ONE
				root.add_child(prop_n)
				return root

	# 1.8 Bespoke sculpted overrides that take priority over legacy generic block_id mappings
	if item_id == "rug_clover_round" and _seasonal_forge().try_build_item(root, item_id):
		return root

	# 2. REAL handcrafted palette-ramped .glb / UGC assets from block_catalog.json FIRST!
	if catalog != null and not idef.is_empty():
		var bid := String(idef.get("block_id", "")).strip_edges()
		if not bid.is_empty() and catalog.has_block(bid):
			var use_var := variant_override.strip_edges()
			if use_var.is_empty():
				use_var = String(idef.get("default_variant", "default")).strip_edges()
			var inst := instantiate_catalog_block(catalog, bid, use_var)
			if inst != null:
				if item_id == "furn_hydrangea_bush":
					inst.scale = Vector3.ONE * 0.86
				root.add_child(inst)
				if HOT_STEAM_DISH_IDS.has(item_id):
					_attach_coffee_steam_quads(root, Vector3(0.0, 0.34, 0.0), 0.88)
				return root

	# 2.5 Curated .glb & 31 builtin_ugc_blueprints upgrades for rugs, cooked dishes, seasonal & heritage furniture!
	if catalog != null and _try_build_curated_catalog_upgrade(root, item_id, catalog, variant_override):
		return root

	# 3. Sculpted procedural 3D models ONLY for items without a dedicated block_catalog .glb!
	match item_id:
		"fruit_apple", "fruit_pear", "fruit_peach", "fruit_cherry", "fruit_orange", "fruit_coconut":
			_build_fruit(root, item_id, catalog)
			return root
		"tree_branch":
			_build_branch(root, catalog)
			return root
		"weed_clump":
			_build_weed(root, catalog)
			return root
		"wood_soft", "wood_normal", "wood_hard":
			_build_wood_bundle(root, item_id)
			return root
		"stone", "clay", "iron_nugget", "gold_nugget":
			_build_mineral(root, item_id)
			return root
		"wasp_nest":
			_build_wasp_nest(root)
			return root
		"medicine":
			_build_medicine_bag(root)
			return root
		"shell_sand_dollar", "shell_coral", "shell_venus_comb", "shell_conch", "shell_cowrie", "shell_giant_clam":
			_build_shell(root, item_id)
			return root
		"forage_pine_mushroom", "forage_chanterelle", "forage_moss_cap", "forage_pinecone", "forage_acorn", "forage_river_pebble", "forage_driftwood", "forage_wild_berry":
			_build_lake_forage(root, item_id, catalog)
			return root
		"bells_bag_1000", "bells_bag_10000", "bells_bag_99000":
			_build_bells_bag(root, item_id)
			return root
		"camp_tent_kit", "partner_cabin_kit":
			_build_tent_kit(root)
			return root
		"camp_cot":
			_build_camp_cot(root)
			return root
		"camp_lantern":
			_build_camp_lantern(root)
			return root
		"camp_radio":
			_build_camp_radio(root)
			return root
		"manila_clam":
			_build_manila_clam(root)
			return root
		"fish_bait":
			_build_fish_bait(root)
			return root
		"fossil_unassessed":
			_build_unassessed_fossil(root)
			return root
		"diy_recipe_card":
			_build_diy_recipe_card(root)
			return root
		"balloon_present":
			_build_balloon_present(root)
			return root
		"furn_campfire":
			_build_campfire(root)
			return root
		"furn_diy_workbench":
			_build_diy_workbench(root)
			return root
		"furn_nook_terminal":
			_build_nook_terminal(root)
			return root
		"furn_bulletin_board":
			_build_bulletin_board(root)
			return root
		"furn_island_flagpole":
			_build_island_flagpole_thumb(root)
			return root
		"furn_stone_stool":
			_build_stone_piece(root, false)
			return root
		"furn_stone_table":
			_build_stone_piece(root, true)
			return root
		"furn_hay_bed":
			_build_hay_bed(root)
			return root
		"furn_brick_oven":
			_build_brick_oven(root)
			return root
		"fence_simple_wood":
			_build_fence(root, false)
			return root
		"fence_stone":
			_build_fence(root, true)
			return root
		"turnip", "turnip_spoiled":
			_build_turnip(root, item_id == "turnip_spoiled", catalog)
			return root
		"customization_kit":
			_build_custom_kit(root, catalog)
			return root
		"nook_miles_ticket", "bell_voucher":
			_build_ticket(root, item_id == "bell_voucher")
			return root
		"wrapping_paper":
			_build_wrapping_paper(root)
			return root
		"tailor_kit":
			_build_tailor_kit(root)
			return root
		"wetsuit_stripe", "wetsuit_leaf":
			_build_wetsuit_item(root, item_id == "wetsuit_leaf")
			return root
		"natural_pearl":
			_build_pearl(root)
			return root
		"star_fragment":
			_build_star_fragment(root, "normal")
			return root
		"large_star_fragment":
			_build_star_fragment(root, "large")
			return root
		"zodiac_star_fragment":
			_build_star_fragment(root, "zodiac")
			return root
		"flower_lily_of_valley":
			_build_lily_of_valley(root, false, catalog)
			return root
		"hha_pennant", "hha_plaque_bronze", "hha_plaque_silver", "hha_plaque_gold", "hha_trophy_bronze", "hha_trophy_silver", "hha_trophy_gold":
			_build_hha_award(root, item_id)
			return root
		"communicator_part", "rusty_part":
			_build_comm_part(root, item_id == "rusty_part")
			return root
		"tool_star_wand":
			_build_star_wand(root)
			return root
		"furn_crescent_chair", "furn_nova_light", "furn_starry_garland":
			_build_starlight_furniture(root, item_id)
			return root
		"furn_mermaid_bed", "furn_mermaid_vanity", "furn_mermaid_shelf":
			_build_mermaid_furniture(root, item_id)
			return root
		"furn_mermaid_lamp":
			_seasonal_forge().try_build_item(root, item_id)
			return root
		"furn_nautical_compass", "furn_harbor_lighthouse", "furn_ship_bottle":
			_build_nautical_furniture(root, item_id)
			return root
		"furn_mushroom_lamp", "furn_pinecone_lantern", "furn_moss_stepping_stones", "furn_driftwood_bench", "furn_lakeside_creel", "furn_firewood_rack":
			_build_lake_furniture(root, item_id, catalog)
			return root
		"ing_fresh_fish_fillet", "ing_fresh_seafood_meat", "spoiled_food", "compost_mulch", "furn_retro_fridge", "furn_garden_planter_box", "furn_terracotta_flowerpot":
			_build_ecology_item(root, item_id, catalog)
			return root
		"furn_tailor_sewing_table", "furn_tailor_garment_rack", "furn_tailor_fitting_curtain", "furn_tailor_sewing", "furn_tailor_rack", "furn_tailor_mannequin", "furn_tailor_booth":
			_build_tailor_prop(root, item_id)
			return root
		"seed_rose_red", "seed_tulip_yellow", "seed_cosmos_white", "sapling_hardwood", "sapling_cedar", "potted_tree":
			_build_seed_or_sapling(root, item_id, item_meta, catalog)
			return root
		"furn_kitchen_stove":
			_build_kitchen_stove(root)
			return root
		"furn_plush_sofa":
			_build_sofa(root)
			return root
		"furn_wardrobe":
			_build_wardrobe(root)
			return root
		"furn_record_player":
			_build_record_player(root)
			return root
		"furn_rug_woven":
			_build_rug(root)
			return root
		"furn_wall_clock":
			_build_wall_clock(root)
			return root
		"furn_ceramic_vase":
			_build_vase(root, catalog)
			return root
		"furn_dining_table":
			_build_table_or_basket(root, false)
			return root

	if item_id.begins_with("tool_"):
		_build_tool(root, item_id)
		return root
	if item_id.begins_with("fish_"):
		_build_fish(root, item_id, db.get_fish(item_id) if db != null else {}, variant_override, item_meta)
		return root
	if item_id.begins_with("bug_"):
		var bnode := IsleBugGeneratorScript.build_bug_node(db.get_bug(item_id) if db != null else {"id": item_id}, true)
		root.add_child(bnode)
		return root
	if item_id.begins_with("fossil_"):
		_build_assessed_fossil(root, item_id, db.get_fossil(item_id) if db != null else {})
		return root
	if item_id.begins_with("music_song_"):
		_build_music_record(root, item_id, db)
		return root
	if item_id.begins_with("sea_"):
		_build_sea_creature(root, item_id, idef)
		return root
	if item_id.begins_with("model_"):
		_build_specimen_trophy(root, item_id, idef, db, catalog)
		return root
	if item_id.begins_with("flower_"):
		_build_mendelian_flower(root, item_id, item_meta, false, catalog)
		return root
	if item_id.begins_with("seed_") or item_id.begins_with("start_"):
		_build_m7_seed_or_start(root, item_id, idef, catalog)
		return root
	if item_id.begins_with("crop_"):
		_build_harvested_crop(root, item_id, catalog)
		return root
	if item_id.begins_with("food_"):
		_build_food_prep_bag(root, item_id)
		return root
	if _seasonal_forge().try_build_item(root, item_id):
		if HOT_STEAM_DISH_IDS.has(item_id):
			_attach_coffee_steam_quads(root, Vector3(0.0, 0.36, 0.0), 0.85)
		return root
	if _try_build_m8_seasonal_item(root, item_id, idef, catalog):
		return root
	if item_id.begins_with("rug_"):
		_build_rug(root)
		return root
	if item_id.begins_with("dish_"):
		_build_cooked_dish(root, item_id)
		return root
	if item_id == "gyroid_fragment":
		_build_gyroid_fragment(root)
		return root
	if item_id.begins_with("gyroid_"):
		_build_gyroid_sculpture(root, item_id, variant_override)
		return root
	if item_id.begins_with("cafe_") or item_id in ["furn_coffee_beans", "furn_bone_china_cup", "furn_coffee_plant", "furn_siphon_brewer", "furn_cafe_curved_counter", "furn_cafe_siphon_rig", "furn_cafe_vintage_grinder", "furn_cafe_barstool", "furn_cafe_back_shelf", "furn_cafe_pendant_trio"]:
		_build_cafe_item_or_prop(root, item_id, catalog)
		return root

	# 4. Headless-safe fallback for any remaining furniture IDs
	match item_id:
		"furn_wooden_chair", "furn_camp_stool":
			_build_chair(root, Color("#C6945A") if item_id == "furn_wooden_chair" else Color("#D8BF92"))
		"furn_wooden_table", "furn_picnic_basket":
			_build_table_or_basket(root, item_id == "furn_picnic_basket")
		"furn_desk_lamp":
			_build_camp_lantern(root)
		"furn_potted_plant":
			_build_potted_plant(root, catalog)
		"furn_tea_set":
			_build_tea_set(root)
		"furn_bookshelf":
			_build_bookshelf(root)
		_:
			var col := Color.html(String(idef.get("color", "#D4A876"))) if not idef.is_empty() else Color("#D4A876")
			_add_box(root, Vector3(0.0, 0.25, 0.0), Vector3(0.50, 0.50, 0.50), col)
	return root


static func _build_fruit(root: Node3D, item_id: String, catalog: ValleyCatalog = null) -> void:
	IslePlant3DScript.build_fruit(root, item_id, catalog, false)


static func _build_branch(root: Node3D, catalog: ValleyCatalog = null) -> void:
	IslePlant3DScript.build_branch(root, catalog)


static func _build_weed(root: Node3D, catalog: ValleyCatalog = null) -> void:
	IslePlant3DScript.build_weed(root, catalog)


static func _build_wood_bundle(root: Node3D, item_id: String) -> void:
	var bark := Color("#D4A876") if item_id == "wood_soft" else (Color("#784C34") if item_id == "wood_hard" else Color("#B37C4A"))
	var core := Color("#F4E4C4") if item_id == "wood_soft" else (Color("#C89B6E") if item_id == "wood_hard" else Color("#E4C494"))
	for off in [Vector3(-0.15, 0.14, 0.0), Vector3(0.15, 0.14, 0.0), Vector3(0.0, 0.34, 0.0)]:
		_add_box(root, off, Vector3(0.24, 0.22, 0.68), bark)
		_add_box(root, off + Vector3(0.0, 0.0, 0.35), Vector3(0.18, 0.16, 0.04), core)
	_add_box(root, Vector3(0.0, 0.22, 0.0), Vector3(0.60, 0.42, 0.10), Color("#C49456"))


static func _build_mineral(root: Node3D, item_id: String) -> void:
	var col := Color("#8C8B88")
	var mid := Color("#767572")
	var hi := Color("#AEACA8")
	match item_id:
		"clay":
			col = Color("#B87650"); mid = Color("#9B5E3E"); hi = Color("#D4966E")
		"iron_nugget":
			col = Color("#5E6A78"); mid = Color("#48525E"); hi = Color("#92A2B4")
		"gold_nugget":
			col = Color("#DFAF3C"); mid = Color("#BE8E2A"); hi = Color("#F8DC78")
	# Grounded faceted mineral cluster (minY == 0.0, zero interpenetrating flat-box Z-slivers)
	_add_m7_cyl(root, Vector3(-0.03, 0.14, 0.01), 0.22, 0.28, 0.28, mid, Vector3(0.0, 18.0, 0.0), 7)
	_add_m7_cyl(root, Vector3(-0.05, 0.27, -0.02), 0.14, 0.23, 0.22, col, Vector3(0.0, 44.0, 0.0), 6)
	_add_m7_cyl(root, Vector3(0.14, 0.12, 0.10), 0.11, 0.16, 0.24, hi, Vector3(0.0, -28.0, 0.0), 6)
	_add_m7_cyl(root, Vector3(-0.15, 0.09, 0.12), 0.09, 0.13, 0.18, hi, Vector3(0.0, 32.0, 0.0), 5)


static func _build_wasp_nest(root: Node3D) -> void:
	# Multi-tiered layered paper-wasp hive with woody twig cap & dark entrance tunnel (minY == 0.0)
	var tiers := [
		[0.055, 0.15, 0.08, 0.11, "#9E8460"],
		[0.155, 0.23, 0.16, 0.11, "#B4966C"],
		[0.265, 0.27, 0.24, 0.13, "#CAA97A"],
		[0.390, 0.24, 0.27, 0.13, "#B89A6E"],
		[0.505, 0.15, 0.23, 0.11, "#D4B688"],
	]
	for t in tiers:
		_add_m7_cyl(root, Vector3(0.0, float(t[0]), 0.0), float(t[1]), float(t[2]), float(t[3]), Color(String(t[4])), Vector3.ZERO, 10)
	_add_m7_cyl(root, Vector3(0.0, 0.59, 0.0), 0.032, 0.048, 0.11, Color("#6C4A32"), Vector3(0.0, 0.0, 12.0), 7)
	_add_m7_cyl(root, Vector3(0.0, 0.19, 0.235), 0.058, 0.058, 0.05, Color("#3E2E28"), Vector3(90.0, 0.0, 0.0), 8)


static func _build_medicine_bag(root: Node3D) -> void:
	_add_box(root, Vector3(0.0, 0.28, 0.0), Vector3(0.54, 0.56, 0.26), Color("#F8F2E6"))
	_add_box(root, Vector3(0.0, 0.54, 0.0), Vector3(0.56, 0.10, 0.28), Color("#E2725C"))
	_add_box(root, Vector3(0.0, 0.28, 0.14), Vector3(0.24, 0.08, 0.04), Color("#D8524A"))
	_add_box(root, Vector3(0.0, 0.28, 0.14), Vector3(0.08, 0.24, 0.04), Color("#D8524A"))


static func _build_shell(root: Node3D, item_id: String) -> void:
	match item_id:
		"shell_sand_dollar":
			_add_box(root, Vector3(0.0, 0.10, 0.0), Vector3(0.62, 0.12, 0.62), Color("#EFE6D6"), Vector3(0.0, 0.4, 0.0))
			_add_box(root, Vector3(0.0, 0.17, 0.0), Vector3(0.34, 0.04, 0.10), Color("#B8A890"))
			_add_box(root, Vector3(0.0, 0.17, 0.0), Vector3(0.10, 0.04, 0.34), Color("#B8A890"))
		"shell_coral":
			_add_box(root, Vector3(0.0, 0.20, 0.0), Vector3(0.18, 0.42, 0.16), Color("#EB887A"))
			_add_box(root, Vector3(-0.20, 0.38, 0.0), Vector3(0.14, 0.36, 0.14), Color("#F2A094"), Vector3(0.0, 0.0, 0.42))
			_add_box(root, Vector3(0.20, 0.38, 0.0), Vector3(0.14, 0.36, 0.14), Color("#F2A094"), Vector3(0.0, 0.0, -0.42))
		"shell_conch":
			_add_sphere(root, Vector3(-0.08, 0.24, 0.0), 0.26, Color("#E48C78"))
			_add_box(root, Vector3(0.20, 0.26, 0.0), Vector3(0.34, 0.22, 0.22), Color("#F0B49E"), Vector3(0.0, 0.0, 0.25))
			_add_box(root, Vector3(0.38, 0.30, 0.0), Vector3(0.16, 0.12, 0.12), Color("#D46C5C"))
		"shell_giant_clam":
			_add_box(root, Vector3(0.0, 0.18, -0.06), Vector3(0.66, 0.24, 0.48), Color("#8AB4C2"))
			_add_box(root, Vector3(0.0, 0.32, 0.06), Vector3(0.58, 0.18, 0.38), Color("#D8EAF0"), Vector3(-0.28, 0.0, 0.0))
		"shell_venus_comb":
			_add_box(root, Vector3(0.0, 0.20, 0.0), Vector3(0.76, 0.14, 0.18), Color("#F0E4D4"))
			_add_sphere(root, Vector3(-0.22, 0.22, 0.0), 0.16, Color("#E6CEB6"))
			for sx in [-0.04, 0.12, 0.28]:
				_add_box(root, Vector3(sx, 0.20, 0.18), Vector3(0.05, 0.05, 0.28), Color("#F4ECE0"))
				_add_box(root, Vector3(sx, 0.20, -0.18), Vector3(0.05, 0.05, 0.28), Color("#F4ECE0"))
		"shell_cowrie":
			_add_sphere(root, Vector3(0.0, 0.22, 0.0), 0.27, Color("#F2DFCA"))
			_add_box(root, Vector3(0.0, 0.38, 0.0), Vector3(0.36, 0.06, 0.08), Color("#A6765C"))
			_add_sphere(root, Vector3(-0.14, 0.30, 0.16), 0.06, Color("#B88464"))
			_add_sphere(root, Vector3(0.14, 0.28, 0.16), 0.06, Color("#B88464"))
		_:
			_add_sphere(root, Vector3(0.0, 0.22, 0.0), 0.26, Color("#E2C6AE"))
			_add_box(root, Vector3(0.0, 0.34, 0.0), Vector3(0.46, 0.10, 0.14), Color("#B88B72"))


static func _build_lake_forage(root: Node3D, item_id: String, catalog: ValleyCatalog = null) -> void:
	IslePlant3DScript.build_lake_forage(root, item_id, catalog)


static func _build_lake_furniture(root: Node3D, item_id: String, catalog: ValleyCatalog = null) -> void:
	## Sculpted bespoke 3D models for all 6 Lake District forest/lakeside DIY furniture items.
	if item_id in ["furn_mushroom_lamp", "furn_moss_stepping_stones"]:
		if IslePlant3DScript.build_botanical_furniture(root, item_id, catalog):
			return
	match item_id:
		"furn_mushroom_lamp":
			# Mossy timber coaster + glowing twin fluted woodland mushrooms
			_add_box(root, Vector3(0.0, 0.06, 0.0), Vector3(0.46, 0.10, 0.44), Color("#5D8657"))
			_add_m7_cyl(root, Vector3(-0.04, 0.24, 0.0), 0.075, 0.095, 0.30, Color("#F3EAD8"), Vector3.ZERO, 10)
			_add_m7_cyl(root, Vector3(-0.04, 0.42, 0.0), 0.16, 0.26, 0.16, Color("#F5C87A"), Vector3.ZERO, 12, 0.0, Color("#FFB85C"), 0.72)
			_add_m7_cyl(root, Vector3(0.14, 0.18, 0.08), 0.048, 0.060, 0.18, Color("#EFE4CE"), Vector3.ZERO, 10)
			_add_m7_cyl(root, Vector3(0.14, 0.28, 0.08), 0.10, 0.16, 0.10, Color("#F2B86A"), Vector3.ZERO, 10, 0.0, Color("#FFA84C"), 0.65)
			root.set_meta("emissive_glow", true)
		"furn_pinecone_lantern":
			# Warm cedar lantern cage + glowing amber hearth candle + pinecone charm
			_add_box(root, Vector3(0.0, 0.05, 0.0), Vector3(0.40, 0.08, 0.40), Color("#7D5032"))
			for lx in [-0.14, 0.14]:
				for lz in [-0.14, 0.14]:
					_add_box(root, Vector3(lx, 0.26, lz), Vector3(0.095, 0.36, 0.095), Color("#6C442B"))
			_add_box(root, Vector3(0.0, 0.26, 0.0), Vector3(0.22, 0.26, 0.22), Color("#FFE294"), Vector3.ZERO, true)
			_add_box(root, Vector3(0.0, 0.48, 0.0), Vector3(0.46, 0.10, 0.46), Color("#8B5A3A"))
			_add_box(root, Vector3(0.0, 0.57, 0.0), Vector3(0.24, 0.08, 0.24), Color("#6C442B"))
			_add_box(root, Vector3(0.18, 0.36, 0.16), Vector3(0.11, 0.14, 0.11), Color("#9E6842"))
			root.set_meta("emissive_glow", true)
		"furn_moss_stepping_stones":
			# Trio of flat mossy alpine river stepping stones
			_add_box(root, Vector3(-0.22, 0.06, 0.14), Vector3(0.46, 0.11, 0.38), Color("#7A928B"), Vector3(0.0, 0.24, 0.0))
			_add_box(root, Vector3(0.22, 0.055, -0.10), Vector3(0.42, 0.10, 0.34), Color("#8DA49C"), Vector3(0.0, -0.32, 0.0))
			_add_box(root, Vector3(-0.02, 0.05, -0.28), Vector3(0.32, 0.09, 0.28), Color("#6A847C"), Vector3(0.0, 0.14, 0.0))
			_add_box(root, Vector3(-0.18, 0.12, 0.18), Vector3(0.20, 0.04, 0.16), Color("#5E8C58"))
			_add_box(root, Vector3(0.26, 0.11, -0.14), Vector3(0.18, 0.04, 0.14), Color("#669660"))
		"furn_driftwood_bench":
			# Sun-bleached lakeside driftwood plank seat on sturdy twin log legs + moss accent
			_add_m7_cyl(root, Vector3(-0.56, 0.20, 0.0), 0.11, 0.14, 0.40, Color("#7F644C"), Vector3.ZERO, 10)
			_add_m7_cyl(root, Vector3(0.56, 0.20, 0.0), 0.11, 0.14, 0.40, Color("#7F644C"), Vector3.ZERO, 10)
			_add_box(root, Vector3(0.0, 0.42, 0.0), Vector3(1.56, 0.12, 0.56), Color("#B49C82"))
			_add_box(root, Vector3(0.0, 0.48, -0.08), Vector3(1.48, 0.04, 0.18), Color("#C6AF95"))
			_add_box(root, Vector3(-0.62, 0.36, 0.20), Vector3(0.22, 0.09, 0.14), Color("#5B8754"))
		"furn_lakeside_creel":
			# Woven bamboo fishing creel basket (fallback when catalog is null)
			_add_box(root, Vector3(0.0, 0.20, 0.0), Vector3(0.46, 0.36, 0.34), Color("#B8905E"))
			_add_box(root, Vector3(0.0, 0.40, 0.0), Vector3(0.50, 0.08, 0.38), Color("#987042"))
			_add_box(root, Vector3(0.0, 0.22, 0.18), Vector3(0.12, 0.14, 0.04), Color("#6C482E"))
		"furn_firewood_rack":
			# Timber firewood rack with pitched rain cap & neatly stacked birch/cedar split logs
			_add_box(root, Vector3(-0.58, 0.46, 0.0), Vector3(0.10, 0.90, 0.52), Color("#6C452B"))
			_add_box(root, Vector3(0.58, 0.46, 0.0), Vector3(0.10, 0.90, 0.52), Color("#6C452B"))
			_add_box(root, Vector3(0.0, 0.06, 0.0), Vector3(1.24, 0.09, 0.50), Color("#7D5032"))
			_add_box(root, Vector3(0.0, 0.94, 0.0), Vector3(1.36, 0.10, 0.64), Color("#5E7A56"))
			for row_i in range(3):
				for col_i in range(4):
					var lx := -0.36 + float(col_i) * 0.24 + (0.06 if (row_i % 2 == 1) else 0.0)
					var ly := 0.20 + float(row_i) * 0.22
					var lc := Color("#A87246") if ((row_i + col_i) % 2 == 0) else Color("#C89B6C")
					_add_m7_cyl(root, Vector3(lx, ly, 0.0), 0.10, 0.10, 0.46, lc, Vector3(90.0, 0.0, 0.0), 8)


static func _build_bells_bag(root: Node3D, item_id: String) -> void:
	var sc := 1.0 if item_id == "bells_bag_1000" else (1.12 if item_id == "bells_bag_10000" else 1.24)
	_add_m7_cyl(root, Vector3(0.0, 0.04 * sc, 0.0), 0.21 * sc, 0.18 * sc, 0.08 * sc, Color("#DFB442"), Vector3.ZERO, 12)
	_add_sphere(root, Vector3(0.0, 0.28 * sc, 0.0), 0.28 * sc, Color("#EAC24C"))
	_add_m7_cyl(root, Vector3(0.0, 0.50 * sc, 0.0), 0.15 * sc, 0.15 * sc, 0.09 * sc, Color("#D8524A"), Vector3.ZERO, 10)
	_add_m7_cyl(root, Vector3(0.0, 0.61 * sc, 0.0), 0.18 * sc, 0.12 * sc, 0.15 * sc, Color("#F4D46E"), Vector3.ZERO, 10)
	# Red star emblem on front
	_add_box(root, Vector3(0.0, 0.28 * sc, 0.265 * sc), Vector3(0.17 * sc, 0.17 * sc, 0.05 * sc), Color("#D8524A"), Vector3(0.0, 0.0, 0.785))


static func _build_tent_kit(root: Node3D) -> void:
	_add_box(root, Vector3(0.0, 0.24, 0.0), Vector3(0.68, 0.38, 0.44), Color("#E6C868"))
	_add_box(root, Vector3(-0.18, 0.24, 0.0), Vector3(0.08, 0.42, 0.48), Color("#7D513B"))
	_add_box(root, Vector3(0.18, 0.24, 0.0), Vector3(0.08, 0.42, 0.48), Color("#7D513B"))
	_add_box(root, Vector3(0.0, 0.46, 0.0), Vector3(0.26, 0.08, 0.12), Color("#6E4832"))


static func _build_camp_cot(root: Node3D) -> void:
	_add_box(root, Vector3(0.0, 0.28, 0.0), Vector3(0.74, 0.12, 0.44), Color("#86AA78"))
	_add_box(root, Vector3(-0.24, 0.36, 0.0), Vector3(0.20, 0.10, 0.34), Color("#F4ECE0"))
	for sx in [-0.28, 0.28]:
		_add_box(root, Vector3(sx, 0.14, 0.0), Vector3(0.11, 0.28, 0.40), Color("#7A6E62"))


static func _build_camp_lantern(root: Node3D) -> void:
	_add_box(root, Vector3(0.0, 0.10, 0.0), Vector3(0.38, 0.18, 0.38), Color("#C67C46"))
	_add_box(root, Vector3(0.0, 0.34, 0.0), Vector3(0.28, 0.32, 0.28), Color("#FFF0A6"))
	_add_box(root, Vector3(0.0, 0.54, 0.0), Vector3(0.42, 0.10, 0.42), Color("#B8683C"))
	_add_box(root, Vector3(0.0, 0.66, 0.0), Vector3(0.22, 0.14, 0.06), Color("#665A4E"))


static func _build_camp_radio(root: Node3D) -> void:
	for fx in [-0.23, 0.23]:
		for fz in [-0.09, 0.09]:
			_add_box(root, Vector3(fx, 0.02, fz), Vector3(0.09, 0.04, 0.07), Color("#423E3A"))
	_add_box(root, Vector3(0.0, 0.24, 0.0), Vector3(0.62, 0.40, 0.28), Color("#76B2AC"))
	_add_box(root, Vector3(-0.14, 0.24, 0.145), Vector3(0.22, 0.24, 0.03), Color("#4A4640"))
	_add_box(root, Vector3(0.16, 0.29, 0.145), Vector3(0.18, 0.11, 0.03), Color("#EFE8DA"))
	_add_m7_cyl(root, Vector3(0.16, 0.16, 0.155), 0.045, 0.045, 0.035, Color("#E4C46A"), Vector3(90.0, 0.0, 0.0), 10)
	_add_box(root, Vector3(0.20, 0.56, 0.0), Vector3(0.055, 0.34, 0.055), Color("#8C8880"), Vector3(0.0, 0.0, -0.25))


static func _build_tool(root: Node3D, item_id: String) -> void:
	var handle_c := Color("#B88450")
	var accent_c := Color("#6E7B88")
	if "golden" in item_id:
		handle_c = Color("#E6B846")
		accent_c = Color("#FFF094")
	elif "flimsy" in item_id:
		handle_c = Color("#CCA26C")
		accent_c = Color("#A89882")

	if "rod" in item_id:
		_add_box(root, Vector3(-0.08, 0.40, 0.0), Vector3(0.09, 0.86, 0.09), handle_c, Vector3(0.0, 0.0, -0.45))
		_add_box(root, Vector3(0.26, 0.48, 0.0), Vector3(0.04, 0.40, 0.04), Color("#EFECE4"))
		_add_sphere(root, Vector3(0.26, 0.24, 0.0), 0.11, Color("#E4564A"))
	elif "net" in item_id:
		# Sculpted angled bamboo handle + open circular green rim hoop + tapered white woven mesh net bag!
		_add_box(root, Vector3(-0.24, 0.24, 0.0), Vector3(0.08, 0.64, 0.08), handle_c, Vector3(0.0, 0.0, -0.78))
		var rim_c := Color("#5CA868") if not ("golden" in item_id) else accent_c
		for seg_i in range(8):
			var ang := float(seg_i) * TAU / 8.0
			var rx := 0.14 + cos(ang) * 0.22
			var rz := sin(ang) * 0.22
			_add_box(root, Vector3(rx, 0.52, rz), Vector3(0.18, 0.07, 0.07), rim_c, Vector3(0.0, -ang + PI * 0.5, 0.0))
		_add_sphere(root, Vector3(0.16, 0.36, -0.04), 0.19, Color("#F6F2E6"))
		_add_sphere(root, Vector3(0.22, 0.22, -0.06), 0.12, Color("#EAE4D4"))
	elif "axe" in item_id:
		_add_box(root, Vector3(-0.06, 0.36, 0.0), Vector3(0.10, 0.78, 0.10), handle_c, Vector3(0.0, 0.0, -0.35))
		_add_box(root, Vector3(0.18, 0.58, 0.0), Vector3(0.32, 0.26, 0.12), accent_c)
	elif "shovel" in item_id:
		_add_box(root, Vector3(0.0, 0.44, 0.0), Vector3(0.09, 0.62, 0.09), handle_c, Vector3(0.0, 0.0, -0.25))
		_add_box(root, Vector3(-0.12, 0.18, 0.0), Vector3(0.28, 0.30, 0.10), accent_c, Vector3(0.0, 0.0, -0.25))
		_add_box(root, Vector3(0.10, 0.76, 0.0), Vector3(0.22, 0.10, 0.09), handle_c)
	elif "watering_can" in item_id:
		_add_box(root, Vector3(-0.04, 0.28, 0.0), Vector3(0.42, 0.38, 0.36), Color("#68A8B8") if not ("golden" in item_id) else accent_c)
		_add_box(root, Vector3(0.28, 0.36, 0.0), Vector3(0.32, 0.10, 0.10), Color("#68A8B8") if not ("golden" in item_id) else accent_c, Vector3(0.0, 0.0, 0.45))
		_add_box(root, Vector3(-0.28, 0.36, 0.0), Vector3(0.12, 0.28, 0.10), handle_c)
	elif "slingshot" in item_id:
		_add_box(root, Vector3(0.0, 0.18, 0.0), Vector3(0.12, 0.32, 0.12), handle_c)
		_add_box(root, Vector3(-0.16, 0.46, 0.0), Vector3(0.10, 0.34, 0.10), handle_c, Vector3(0.0, 0.0, 0.35))
		_add_box(root, Vector3(0.16, 0.46, 0.0), Vector3(0.10, 0.34, 0.10), handle_c, Vector3(0.0, 0.0, -0.35))
		_add_box(root, Vector3(0.0, 0.56, 0.0), Vector3(0.36, 0.06, 0.06), Color("#E06452"))
	elif "vault_pole" in item_id:
		_add_box(root, Vector3(0.0, 0.44, 0.0), Vector3(0.10, 0.96, 0.10), handle_c, Vector3(0.0, 0.0, -0.45))
		_add_box(root, Vector3(0.0, 0.44, 0.0), Vector3(0.13, 0.18, 0.13), Color("#E27A54"), Vector3(0.0, 0.0, -0.45))
	elif "ladder" in item_id:
		_add_box(root, Vector3(-0.18, 0.42, 0.0), Vector3(0.08, 0.84, 0.08), handle_c)
		_add_box(root, Vector3(0.18, 0.42, 0.0), Vector3(0.08, 0.84, 0.08), handle_c)
		for ry in [0.16, 0.34, 0.52, 0.70]:
			_add_box(root, Vector3(0.0, ry, 0.0), Vector3(0.38, 0.07, 0.07), Color("#D2A470"))


static func _build_chair(root: Node3D, col: Color) -> void:
	_add_box(root, Vector3(0.0, 0.28, 0.0), Vector3(0.46, 0.09, 0.46), col)
	_add_box(root, Vector3(0.0, 0.54, -0.18), Vector3(0.46, 0.46, 0.09), col)
	for sx in [-0.17, 0.17]:
		for sz in [-0.17, 0.17]:
			_add_box(root, Vector3(sx, 0.14, sz), Vector3(0.11, 0.28, 0.11), col.darkened(0.14))


static func add_retail_plinth(node: Node3D, fp: Vector2i, row: int) -> void:
	var h := 0.31
	for part in node.get_children():
		if part is Node3D:
			part.position.y += h
	var width := fp.x * 0.5 + 0.42
	var depth := fp.y * 0.5 + 0.44
	var fabric := Color("#CB7954") if row < -8 else (Color("#508C85") if row < 0 else Color("#D59853"))
	_add_box(node, Vector3(0, 0.12, 0), Vector3(width, 0.24, depth), Color("#875238"))
	_add_box(node, Vector3(0, 0.245, 0), Vector3(width + 0.05, 0.07, depth + 0.05), Color("#F7D595"))
	_add_box(node, Vector3(0, 0.29, 0), Vector3(width - 0.12, 0.04, depth - 0.12), fabric)
	# Price ticket and brass clip belong to the picked item and leave with it.
	var edge := depth * 0.5 + 0.08
	_add_box(node, Vector3(0, 0.24, edge), Vector3(0.88, 0.42, 0.1), Color("#843E33"))
	_add_box(node, Vector3(0, 0.24, edge + 0.06), Vector3(0.78, 0.32, 0.05), Color("#FFF1C6"))
	_add_box(node, Vector3(-0.25, 0.24, edge + 0.1), Vector3(0.16, 0.18, 0.03), Color("#D44838"))
	_add_box(node, Vector3(0.11, 0.24, edge + 0.1), Vector3(0.34, 0.07, 0.03), Color("#97654E"))


static func dress_showroom(shell: Node3D, spec: Dictionary) -> void:
	var width := float(spec.width_m)
	var depth := float(spec.depth_m)
	var wall_z := -depth * 0.5 + 0.24
	var rid := String(spec.get("room_id", "main"))
	var ivory := Color("#FFEDC8")
	var wood := Color("#995F43")
	if rid == "upstairs":
		# Cozy private living area rug instead of retail canopy & signage.
		_add_box(shell, Vector3(-1.2, 0.018, 1.4), Vector3(6.6, 0.03, 4.0), Color("#D9A87E"))
		_add_box(shell, Vector3(-1.2, 0.028, 1.4), Vector3(5.9, 0.02, 3.3), Color("#F4E1C1"))
		return
	var main: bool = rid == "main"
	var tones := {
		"main": Color("#418780"),
		"left": Color("#C2764B"),
		"clothes": Color("#B65769"),
		"right": Color("#6D974B"),
	}
	var tone: Color = tones.get(rid, Color("#418780"))
	# Shopfront canopy, ticket rail, and welcoming carpet runners.
	var rail_y := float(spec.wall_height_m) - 0.5
	for i in int(width):
		var x := i - (width - 1.0) * 0.5
		var col := tone if i % 2 == 0 else ivory
		_add_box(shell, Vector3(x, rail_y, wall_z + 0.38), Vector3(1.0, 0.14, 1.43), col, Vector3(0.34, 0, 0))
		_add_box(shell, Vector3(x, rail_y - 0.43, wall_z + 1.02), Vector3(1.0, 0.46, 0.14), col)
		_add_box(shell, Vector3(x, rail_y - 0.69, wall_z + 1.02), Vector3(0.77, 0.10, 0.14), col)
	_add_box(shell, Vector3(0, rail_y + 0.26, wall_z), Vector3(width, 0.16, 0.42), wood)
	if not main:
		_add_box(shell, Vector3(0, 0.016, 1.11), Vector3(width, 0.03, 2.30), tone)
		for z in [0.14, 2.08]:
			_add_box(shell, Vector3(0, 0.04, z), Vector3(width, 0.02, 0.086), Color("#F7CB80"))
		if rid == "clothes":
			# One unified boutique showcase carpet under the upper 5-mannequin runway + one calm fitting mat.
			_add_box(shell, Vector3(-0.5, 0.018, -3.2), Vector3(16.6, 0.024, 3.8), Color("#D8A49B"))
			_add_box(shell, Vector3(-0.5, 0.028, -3.2), Vector3(15.8, 0.02, 3.0), Color("#FAF0DA"))
			_add_box(shell, Vector3(9.8, 0.018, -5.8), Vector3(4.0, 0.024, 4.2), Color("#C9838B"))
			_add_box(shell, Vector3(9.8, 0.028, -5.8), Vector3(3.3, 0.02, 3.5), Color("#F8E9D0"))
			for x in [-7.8, 0.0, 7.8]:
				_add_cyl(shell, Vector3(x, 5.56, wall_z + 1.55), 0.04, 0.04, 1.05, wood)
				_add_cyl(shell, Vector3(x, 5.04, wall_z + 1.55), 0.46, 0.22, 0.36, Color("#EAB054"))
				_add_sphere(shell, Vector3(x, 4.86, wall_z + 1.55), 0.18, ivory)
		elif rid == "right":
			# Symmetrical long display mats framing the upper & front general store bays cleanly.
			_add_box(shell, Vector3(0.0, 0.018, -2.5), Vector3(21.6, 0.024, 3.2), Color("#92A578"))
			_add_box(shell, Vector3(0.0, 0.028, -2.5), Vector3(20.8, 0.02, 2.5), Color("#ECE3C8"))
			_add_box(shell, Vector3(0.0, 0.018, 5.6), Vector3(21.6, 0.024, 3.2), Color("#92A578"))
			_add_box(shell, Vector3(0.0, 0.028, 5.6), Vector3(20.8, 0.02, 2.5), Color("#ECE3C8"))
			for x in [-8.2, 0.0, 8.2]:
				_add_cyl(shell, Vector3(x, 5.56, wall_z + 1.55), 0.04, 0.04, 1.05, wood)
				_add_cyl(shell, Vector3(x, 5.04, wall_z + 1.55), 0.46, 0.22, 0.36, Color("#EAB054"))
				_add_sphere(shell, Vector3(x, 4.86, wall_z + 1.55), 0.18, ivory)
		return
	var runner := Color("#AD5441")
	var hx := width * 0.5
	var hz := depth * 0.5
	# Entry carpet leading straight from the south doorway to the front reception counter.
	var entry_len := maxf(4.8, hz - 0.6)
	var entry_cz := hz - entry_len * 0.5
	_add_box(shell, Vector3(0, 0.024, entry_cz), Vector3(3.10, 0.034, entry_len), runner)
	for x in [-1.35, 1.35]:
		_add_box(shell, Vector3(x, 0.052, entry_cz), Vector3(0.09, 0.02, entry_len - 0.2), ivory)
	# Branch carpets flush with every side wing entrance, staying clear of counter & corner lamps.
	for door in RoomShellBuilder.doors(spec):
		var d_target := String(door.get("target", ""))
		var foot := RoomShellBuilder.room_door_foot_for(spec, door)
		var is_l := String(door.get("side", "")) == "left"
		var b_col := Color("#C2764B") if d_target == "left" else (Color("#B65769") if d_target == "clothes" else Color("#6D974B"))
		var b_len := (hx - 2.6) if d_target != "clothes" else (hx - 1.55)
		var b_cx := (-hx + b_len * 0.5) if is_l else (hx - b_len * 0.5)
		_add_box(shell, Vector3(b_cx, 0.016, foot.z), Vector3(b_len, 0.03, 1.95), b_col)
	for x in [-5.4, 0.0, 5.4]:
		_add_cyl(shell, Vector3(x, 5.42, wall_z + 1.55), 0.04, 0.04, 1.05, wood)
		_add_cyl(shell, Vector3(x, 4.90, wall_z + 1.55), 0.48, 0.23, 0.36, Color("#EAB054"))
		_add_sphere(shell, Vector3(x, 4.72, wall_z + 1.55), 0.19, ivory)
	# Wooden department signboards mounted above every wing entrance in the front lobby.
	for door in RoomShellBuilder.doors(spec):
		var d_target := String(door.get("target", ""))
		var sign_board := Node3D.new()
		shell.add_child(sign_board)
		sign_board.position = (load("res://scripts/room_shell_builder.gd")).room_door_center_for(spec, door) + Vector3(0, 3.44, 0.54)
		_add_box(sign_board, Vector3.ZERO, Vector3(1.22, 1.03, 0.16), Color("#80543E"))
		_add_box(sign_board, Vector3(0, 0, 0.09), Vector3(1.07, 0.89, 0.06), Color("#FFF2C7"))
		if d_target == "left":
			# Furniture wing motif (cozy sofa/chair silhouette)
			_add_box(sign_board, Vector3(0, -0.08, 0.16), Vector3(0.76, 0.24, 0.07), Color("#C2764B"))
			_add_box(sign_board, Vector3(0, 0.14, 0.16), Vector3(0.58, 0.26, 0.07), Color("#D88E5F"))
			for sx in [-0.30, 0.30]:
				_add_box(sign_board, Vector3(sx, -0.24, 0.16), Vector3(0.11, 0.16, 0.07), Color("#7D4C34"))
		elif d_target == "clothes":
			# Clothing wing motif (garment silhouette)
			_add_box(sign_board, Vector3(0, 0, 0.16), Vector3(0.47, 0.62, 0.07), Color("#BA5865"))
			_add_box(sign_board, Vector3(0, 0.19, 0.16), Vector3(0.85, 0.29, 0.07), Color("#BA5865"))
		else:
			# Tools & supplies wing motif (sprout & tools)
			_add_box(sign_board, Vector3(0, -0.13, 0.16), Vector3(0.09, 0.4, 0.06), Color("#457458"))
			for side_x in [-1, 1]:
				_add_box(sign_board, Vector3(side_x * 0.17, 0.12, 0.16), Vector3(0.24, 0.44, 0.07), Color("#548C58"), Vector3(0, 0, -side_x * 0.8))



static func _build_isolated_fixture_book(id: String, slot: String, display_dye: int) -> Variant:
	var VoxelBridge := preload("res://scripts/voxel_character/voxel_recipe_bridge.gd")
	var VoxelPatterns := preload("res://scripts/voxel_character/voxel_patterns.gd")
	var tmp_cl := Closet.new()
	tmp_cl.grant_garment(id, display_dye)
	tmp_cl.equip_garment(slot, id, display_dye)
	var book := VoxelBridge.book_from_recipe(tmp_cl.apply_to_recipe({}))
	book.tone = Color("#DFC29E")
	book.images["skin"] = VoxelPatterns.bare(book.tone)
	book.images["face"] = VoxelPatterns.blank("face")
	book.settings["bangs"] = (VoxelPatterns.OPTIONS["bangs"] as Array).size() - 1
	book.settings["sides"] = (VoxelPatterns.OPTIONS["sides"] as Array).size() - 1
	book.settings["rear"] = (VoxelPatterns.OPTIONS["rear"] as Array).size() - 1
	book.settings["locks"] = 0
	book.settings["ratio"] = 2
	if slot != "outfit":
		book.settings["top"] = VoxelPatterns.Wardrobe.EMPTY["top"]
		book.dyes.erase("top")
	if slot != "bottom":
		book.settings["bottom"] = VoxelPatterns.Wardrobe.EMPTY["bottom"]
		book.dyes.erase("bottom")
	if slot != "shoes":
		book.settings["shoes"] = VoxelPatterns.Wardrobe.EMPTY["shoes"]
		book.dyes.erase("shoes")
	if slot != "hat":
		book.settings["hat"] = VoxelPatterns.Wardrobe.EMPTY["hat"]
		book.dyes.erase("hat")
	if slot != "back":
		book.settings["back"] = VoxelPatterns.Wardrobe.EMPTY["back"]
		book.dyes.erase("back")
	if slot == "glasses":
		book.settings["pin"] = 2
		book.clip_id = ""
		book.clip_dye = ""
	elif slot == "clip":
		book.settings["pin"] = 1
	else:
		book.settings["pin"] = 0
		book.clip_id = ""
		book.clip_dye = ""
	book.rebuild()
	return book


static func _apply_accessory_rig_mask(arig: Node3D, slot: String) -> void:
	if arig == null:
		return
	var torso := arig.get("torso_pivot") as Node3D
	var head := arig.get("head_pivot") as Node3D
	var jmap: Dictionary = arig.get("joints") as Dictionary if arig.get("joints") is Dictionary else {}
	var r_leg := jmap.get("右腿", null) as Node3D
	var l_leg := jmap.get("左腿", null) as Node3D
	var r_arm := jmap.get("右臂", null) as Node3D
	var l_arm := jmap.get("左臂", null) as Node3D
	if slot in ["hat", "glasses", "clip"]:
		if torso != null: torso.visible = false
		if r_leg != null: r_leg.visible = false
		if l_leg != null: l_leg.visible = false
		if head != null: head.visible = true
	elif slot == "shoes":
		if head != null: head.visible = false
		if torso != null: torso.visible = false
		if r_leg != null: r_leg.visible = true
		if l_leg != null: l_leg.visible = true
	elif slot == "back":
		if head != null: head.visible = false
		if r_leg != null: r_leg.visible = false
		if l_leg != null: l_leg.visible = false
		if torso != null: torso.visible = true
		if r_arm != null: r_arm.visible = false
		if l_arm != null: l_arm.visible = false


static func _configure_accessory_rig_pose(root: Node3D, arig: Node3D, slot: String, brass: Color, oak: Color) -> void:
	_apply_accessory_rig_mask(arig, slot)
	if slot in ["hat", "glasses", "clip"]:
		_add_cyl(root, Vector3(0, 0.80, 0), 0.12, 0.14, 0.04, oak)
		_add_cyl(root, Vector3(0, 0.88, 0), 0.045, 0.045, 0.14, brass)
		arig.scale = Vector3.ONE * 0.74
		arig.position = Vector3(0.0, 0.14, 0.0)
		arig.rotation_degrees.y = -20.0 if slot == "clip" else (8.0 if slot == "glasses" else 16.0)
	elif slot == "shoes":
		_add_box(root, Vector3(0, 0.80, -0.02), Vector3(0.38, 0.05, 0.34), oak, Vector3(10.0, 0.0, 0.0))
		arig.scale = Vector3.ONE * 0.92
		arig.position = Vector3(0.0, 0.82, 0.02)
		arig.rotation_degrees = Vector3(10.0, 26.0, 0.0)
	else:
		_add_cyl(root, Vector3(0, 0.84, 0), 0.045, 0.045, 0.16, brass)
		arig.scale = Vector3.ONE * 0.84
		arig.position = Vector3(0.0, 0.56, 0.0)
		arig.rotation_degrees.y = 156.0


static func recolor_shop_fixture(fnode: Node3D, id: String, display_dye: int) -> bool:
	if fnode == null or not is_instance_valid(fnode):
		return false
	var slot := Closet.slot_for_garment(id)
	if slot.is_empty():
		return false
	var mrig := fnode.get_node_or_null("MannequinRig") as Node3D
	var arig := fnode.get_node_or_null("AccessoryRig") as Node3D
	var target_rig := mrig if mrig != null else arig
	if target_rig == null or not target_rig.has_method("apply_book"):
		return false
	var book: Variant = _build_isolated_fixture_book(id, slot, display_dye)
	target_rig.call("apply_book", book)
	if arig != null:
		_apply_accessory_rig_mask(arig, slot)
	fnode.set_meta("shop_fixture_dye", display_dye)
	return true

static func build_shop_fixture(kind: String, id: String, display_dye: int = 0) -> Node3D:
	var root := Node3D.new()
	var oak := Color("#C78A57")
	var trim := Color("#80513E")
	var cream := Color("#FFF2C7")
	var brass := Color("#F2BD58")
	var sage := Color("#518977")
	if kind in ["mannequin", "accessory_stand"]:
		var slot := Closet.slot_for_garment(id)
		if slot.is_empty():
			slot = "outfit"
		var VoxelRig := preload("res://scripts/voxel_character/voxel_actor_rig.gd")
		var book: Variant = _build_isolated_fixture_book(id, slot, display_dye)
		if kind == "mannequin":
			# True 3D faceless warm-birch VoxelActorRig boutique mannequin on a low wooden pedestal (1:1 WYSIWYG!).
			_add_cyl(root, Vector3(0, 0.04, 0), 0.50, 0.46, 0.08, trim)
			_add_cyl(root, Vector3(0, 0.09, 0), 0.42, 0.40, 0.04, oak)
			_add_cyl(root, Vector3(0, 0.115, 0), 0.15, 0.15, 0.02, brass)
			var rig := VoxelRig.new()
			rig.name = "MannequinRig"
			rig.position = Vector3(0.0, 0.11, 0.0)
			rig.rotation_degrees.y = 148.0 if slot == "back" else (-16.0 if slot == "clip" else 14.0)
			root.add_child(rig)
			rig.setup(book)
			rig.set_process(false)
			root.set_meta("shop_fixture_kind", "mannequin")
			root.set_meta("mannequin_garment_id", id)
			root.set_meta("mannequin_slot", slot)
			return root
		# Sculpted 3D Nintendo Able-Sisters-style Accessory Display Plinth (Hat/Glasses/Clip head-stand, Shoe riser, Back bust!)
		_add_box(root, Vector3(0, 0.05, 0), Vector3(0.58, 0.10, 0.58), trim)
		_add_box(root, Vector3(0, 0.39, 0), Vector3(0.42, 0.58, 0.42), oak)
		_add_box(root, Vector3(0, 0.71, 0), Vector3(0.54, 0.07, 0.54), trim)
		_add_box(root, Vector3(0, 0.76, 0), Vector3(0.46, 0.04, 0.46), cream)
		var arig := VoxelRig.new()
		arig.name = "AccessoryRig"
		root.add_child(arig)
		arig.setup(book)
		arig.set_process(false)
		_configure_accessory_rig_pose(root, arig, slot, brass, oak)
		root.set_meta("shop_fixture_kind", "accessory_stand")
		root.set_meta("mannequin_garment_id", id)
		root.set_meta("mannequin_slot", slot)
		return root
	if kind in ["tools", "garden", "crops"]:
		sage = {"tools": Color("#577888"), "garden": Color("#568854"), "crops": Color("#BE674A")}[kind]
		_add_box(root, Vector3(0, 1.52, -0.36), Vector3(2.92, 2.96, 0.16), trim)
		for side in [-1, 1]:
			_add_box(root, Vector3(side * 1.43, 1.51, 0), Vector3(0.14, 3.0, 0.94), oak)
			_add_box(root, Vector3(side * 0.69, 0.48, 0), Vector3(1.34, 0.8, 0.92), sage)
			_add_sphere(root, Vector3(side * 0.19, 0.58, 0.51), 0.08, brass)
		for h in [0.08, 0.94, 1.94, 2.96]:
			_add_box(root, Vector3(0, h, 0), Vector3(3.1, 0.14, 1.04), oak)
		for i in range(5):
			var x := (i - 2) * 0.52
			if kind == "tools":
				# Display real 3D voxel tools on the wooden shop tool rack (WYSIWYG with held tools!)
				var rack_pids := ["fishing_rod", "bug_net", "camp_axe_iron", "shovel", "watering_can"]
				var v_shelf := IsleVoxelToolForgeScript.build_voxel_tool(rack_pids[i], "")
				if v_shelf != null:
					var sc := 0.44 if i == 0 else (0.52 if i in [1, 3] else 0.58)
					v_shelf.scale = Vector3.ONE * sc
					if i == 0:
						v_shelf.position = Vector3(x - 0.06, 2.12, 0.14)
						v_shelf.rotation_degrees = Vector3(-12.0, -72.0, -14.0)
					elif i == 4:
						v_shelf.position = Vector3(x, 1.38, 0.16)
						v_shelf.rotation_degrees = Vector3(0.0, -52.0, 0.0)
					else:
						v_shelf.position = Vector3(x, 2.24, 0.16)
						v_shelf.rotation_degrees = Vector3(-8.0, -34.0, -18.0)
					root.add_child(v_shelf)
				continue
			_add_box(root, Vector3(x, 1.31, 0.13), Vector3(0.43, 0.58, 0.38), cream)
			_add_box(root, Vector3(x, 1.45, 0.34), Vector3(0.42, 0.17, 0.04), sage if i % 2 else brass)
			_add_sphere(root, Vector3(x, 1.2, 0.34), 0.075, Color("#BD5746"))
			_add_cyl(root, Vector3(x, 2.24, 0.04), 0.15, 0.22, 0.44, Color("#C26949"))
			_add_sphere(root, Vector3(x, 2.52, 0.04), 0.22, Color("#8AB05A") if i % 2 else sage)
		return root
	var tailor := kind == "tailor"
	_add_box(root, Vector3(0, 0.52, 0), Vector3(1.94, 1.04, 1.14), trim)
	_add_box(root, Vector3(0, 0.55, 0.58), Vector3(1.75, 0.77, 0.08), Color("#BE706B") if tailor else sage)
	_add_box(root, Vector3(0, 1.07, 0), Vector3(2.14, 0.16, 1.33), oak)
	_add_box(root, Vector3(0, 0.55, 0.65), Vector3(0.66, 0.28, 0.06), cream)
	if kind == "hats":
		for i in range(3):
			var x := (i - 1) * 0.67
			var hue: Color = [sage, brass, Color("#B34C58")][i]
			_add_cyl(root, Vector3(x, 1.2, 0), 0.34, 0.34, 0.08, hue)
			_add_cyl(root, Vector3(x, 1.38, 0), 0.25, 0.22, 0.32, hue)
	elif kind == "tools_table":
		for i in range(3):
			var x := (i - 1) * 0.63
			_add_cyl(root, Vector3(x, 1.42, 0), 0.26, 0.3, 0.55, Color("#689AA7"))
			_add_box(root, Vector3(x, 1.74, 0), Vector3(0.4, 0.11, 0.18), trim)
	elif kind in ["seed_trays", "flowers"]:
		for i in range(4):
			for z in [-0.27, 0.27]:
				var x := (i - 1.5) * 0.48
				_add_cyl(root, Vector3(x, 1.32, z), 0.14, 0.2, 0.34, Color("#BB6444"))
				if kind == "flowers":
					_add_sphere(root, Vector3(x, 1.81, z), 0.16, brass if i % 2 else Color("#E3544E"))
				for side in [-1, 1]:
					_add_box(root, Vector3(x + side * 0.09, 1.58, z), Vector3(0.15, 0.28, 0.2), Color("#96BD61"), Vector3(0, 0, -side * 0.8))
	elif tailor:
		for i in range(3):
			_add_box(root, Vector3(-0.4, 1.23 + 0.15 * i, 0), Vector3(0.76, 0.14, 0.64), [sage, cream, Color("#CA555D")][i])
		for i in range(2):
			_add_cyl(root, Vector3(0.34 + i * 0.33, 1.36, 0), 0.14, 0.14, 0.42, brass if i else cream)
	else:
		for side in [-1, 1]:
			_add_box(root, Vector3(side * 1.52, 0.52, 0), Vector3(1.12, 1.04, 1.14), sage)
			_add_box(root, Vector3(side * 1.58, 1.07, 0), Vector3(1.15, 0.16, 1.33), oak)
			_add_box(root, Vector3(side * 1.64, 1.45, 0), Vector3(0.78, 0.6, 0.74), Color("#DC9764"))
			_add_box(root, Vector3(side * 1.64, 1.45, 0), Vector3(0.16, 0.62, 0.76), cream)
		_add_box(root, Vector3(-0.36, 1.31, 0), Vector3(0.89, 0.32, 0.71), cream)
		_add_box(root, Vector3(-0.36, 1.58, -0.18), Vector3(0.73, 0.32, 0.31), trim)
		_add_box(root, Vector3(-0.36, 1.58, 0), Vector3(0.55, 0.19, 0.07), sage)
		_add_sphere(root, Vector3(0.56, 1.19, 0), 0.21, brass)
	return root


static func _build_table_or_basket(root: Node3D, is_basket: bool) -> void:
	if is_basket:
		_add_box(root, Vector3(0.0, 0.22, 0.0), Vector3(0.56, 0.34, 0.40), Color("#C69A64"))
		_add_box(root, Vector3(0.0, 0.40, 0.0), Vector3(0.58, 0.08, 0.42), Color("#E46B5C"))
		_add_box(root, Vector3(0.0, 0.54, 0.0), Vector3(0.32, 0.20, 0.08), Color("#94643E"))
	else:
		_add_box(root, Vector3(0.0, 0.44, 0.0), Vector3(0.68, 0.10, 0.54), Color("#C28E58"))
		for sx in [-0.26, 0.26]:
			for sz in [-0.20, 0.20]:
				_add_box(root, Vector3(sx, 0.22, sz), Vector3(0.09, 0.44, 0.09), Color("#98683C"))


static func _build_potted_plant(root: Node3D, catalog: ValleyCatalog = null) -> void:
	IslePlant3DScript.build_botanical_furniture(root, "furn_potted_plant", catalog)


static func _build_tea_set(root: Node3D) -> void:
	_add_box(root, Vector3(0.0, 0.06, 0.0), Vector3(0.62, 0.06, 0.46), Color("#B88654"))
	_add_sphere(root, Vector3(-0.10, 0.24, 0.0), 0.18, Color("#88B4A8"))
	_add_box(root, Vector3(0.18, 0.18, 0.08), Vector3(0.14, 0.14, 0.14), Color("#FAF4E6"))


static func _build_bookshelf(root: Node3D) -> void:
	_add_box(root, Vector3(0.0, 0.42, 0.0), Vector3(0.62, 0.80, 0.28), Color("#8E5E3E"))
	_add_box(root, Vector3(-0.14, 0.56, 0.04), Vector3(0.16, 0.20, 0.22), Color("#D86858"))
	_add_box(root, Vector3(0.08, 0.56, 0.04), Vector3(0.18, 0.18, 0.22), Color("#6AA878"))
	_add_box(root, Vector3(0.0, 0.26, 0.04), Vector3(0.42, 0.20, 0.22), Color("#6A8EB8"))


static func _build_manila_clam(root: Node3D) -> void:
	# Sculpted ribbed bivalve Manila clam shell (asari) with bold coastal taupe/umber fan stripes & ivory lip!
	# Dark-umber hinged umbo beak at rear (-Z)
	_add_m7_sphere_scaled(root, Vector3(0.0, 0.14, -0.19), 0.125, Vector3(1.15, 0.85, 0.88), Color("#786552"))
	# Upper & lower domed fan valves
	_add_m7_sphere_scaled(root, Vector3(0.0, 0.175, 0.02), 0.245, Vector3(1.24, 0.42, 0.96), Color("#D2BE9E"), Vector3(-6.0, 0.0, 0.0))
	_add_m7_sphere_scaled(root, Vector3(0.0, 0.095, 0.02), 0.235, Vector3(1.20, 0.34, 0.94), Color("#8C7862"), Vector3(6.0, 0.0, 0.0))
	# Prominent dark-umber & sand-cream concentric growth bands sitting proud on upper shell
	_add_m7_sphere_scaled(root, Vector3(0.0, 0.252, -0.04), 0.19, Vector3(1.14, 0.18, 0.66), Color("#7E6B58"), Vector3(-6.0, 0.0, 0.0))
	_add_m7_sphere_scaled(root, Vector3(0.0, 0.270, -0.09), 0.135, Vector3(1.06, 0.16, 0.50), Color("#E8DBC2"), Vector3(-6.0, 0.0, 0.0))
	# Crisp proud radiating clam ribs fanning from umbo hinge toward curved front edge
	for ri in range(-2, 3):
		var ang := float(ri) * 21.0
		var rx := sin(deg_to_rad(ang)) * 0.165
		var rz := cos(deg_to_rad(ang)) * 0.065
		var rib_c := Color("#665544") if (absi(ri) % 2 == 0) else Color("#EFE4CE")
		_add_m7_sphere_scaled(root, Vector3(rx, 0.248, 0.05 + rz), 0.052, Vector3(0.66, 0.48, 3.05), rib_c, Vector3(-11.0, ang, 0.0))
	# Crisp pearlescent cream front lip seam between upper and lower valves
	_add_m7_sphere_scaled(root, Vector3(0.0, 0.135, 0.22), 0.092, Vector3(2.50, 0.34, 0.52), Color("#FAF4E6"))


static func _build_fish_bait(root: Node3D) -> void:
	# Tied kraft-paper fish bait pouch with ruffled top, coral tie, cream/blue wave label & golden bait pellets
	_add_box(root, Vector3(-0.04, 0.22, -0.02), Vector3(0.46, 0.40, 0.30), Color("#D2AE78"))
	_add_box(root, Vector3(-0.04, 0.44, -0.02), Vector3(0.32, 0.08, 0.22), Color("#D8684A"))
	_add_box(root, Vector3(-0.04, 0.54, -0.02), Vector3(0.40, 0.14, 0.24), Color("#E4C796"))
	_add_box(root, Vector3(-0.04, 0.24, 0.14), Vector3(0.32, 0.18, 0.03), Color("#FAF4E6"))
	_add_box(root, Vector3(-0.04, 0.23, 0.16), Vector3(0.24, 0.06, 0.02), Color("#52A2D4"))
	# Scattered golden-amber bait granules right beside the pouch
	_add_sphere(root, Vector3(0.22, 0.06, 0.16), 0.065, Color("#E4B65A"))
	_add_sphere(root, Vector3(0.30, 0.05, 0.06), 0.055, Color("#C88E38"))
	_add_sphere(root, Vector3(0.14, 0.05, 0.24), 0.050, Color("#F2CE72"))
	_add_sphere(root, Vector3(0.26, 0.05, 0.24), 0.052, Color("#D89E44"))


static func _build_unassessed_fossil(root: Node3D) -> void:
	# Sculpted sky-blue fossilized stone disc (minY == 0.0) with raised 8-chamber cream ammonite spiral!
	_add_m7_cyl(root, Vector3(0.0, 0.035, 0.0), 0.24, 0.26, 0.07, Color("#457DA6"), Vector3.ZERO, 12)
	_add_m7_cyl(root, Vector3(0.0, 0.30, 0.0), 0.30, 0.30, 0.20, Color("#5696C2"), Vector3(90.0, 0.0, 0.0), 14)
	_add_m7_cyl(root, Vector3(0.0, 0.30, 0.0), 0.24, 0.24, 0.23, Color("#62A2CE"), Vector3(90.0, 0.0, 0.0), 14)
	for si in range(9):
		var t := float(si) / 8.0
		var ang := 0.35 + t * TAU * 1.32
		var rad := lerpf(0.025, 0.175, t)
		var seg_r := lerpf(0.026, 0.056, t)
		var pos_s := Vector3(cos(ang) * rad, 0.30 + sin(ang) * rad, 0.125)
		_add_m7_cyl(root, pos_s, seg_r, seg_r * 1.06, 0.036, Color("#F0E6D0") if si % 2 == 0 else Color("#DFD2B8"), Vector3(90.0, 0.0, 0.0), 8)


static func _build_diy_recipe_card(root: Node3D) -> void:
	_add_box(root, Vector3(0.0, 0.28, 0.0), Vector3(0.62, 0.44, 0.10), Color("#F4E6C8"), Vector3(-0.18, 0.22, 0.0))
	_add_box(root, Vector3(0.0, 0.38, 0.05), Vector3(0.56, 0.14, 0.05), Color("#E4CCA2"), Vector3(-0.18, 0.22, 0.0))
	_add_sphere(root, Vector3(0.0, 0.28, 0.09), 0.11, Color("#E67A52"))


static func _build_balloon_present(root: Node3D) -> void:
	_add_box(root, Vector3(0.0, 0.26, 0.0), Vector3(0.52, 0.48, 0.52), Color("#E26B5C"))
	_add_box(root, Vector3(0.0, 0.26, 0.0), Vector3(0.56, 0.50, 0.12), Color("#F4D668"))
	_add_box(root, Vector3(0.0, 0.26, 0.0), Vector3(0.12, 0.50, 0.56), Color("#F4D668"))
	_add_sphere(root, Vector3(0.0, 0.54, 0.0), 0.12, Color("#F4D668"))


static func _build_campfire(root: Node3D) -> void:
	for i in range(6):
		var a := float(i) * TAU / 6.0
		_add_box(root, Vector3(cos(a) * 0.26, 0.08, sin(a) * 0.26), Vector3(0.14, 0.14, 0.14), Color("#8C8A84"))
	_add_box(root, Vector3(0.0, 0.14, 0.0), Vector3(0.46, 0.10, 0.10), Color("#7A4E32"), Vector3(0.0, 0.6, 0.0))
	_add_box(root, Vector3(0.0, 0.14, 0.0), Vector3(0.46, 0.10, 0.10), Color("#6A4028"), Vector3(0.0, -0.6, 0.0))
	_add_box(root, Vector3(0.0, 0.34, 0.0), Vector3(0.24, 0.36, 0.24), Color("#F2783C"))
	_add_box(root, Vector3(0.0, 0.38, 0.0), Vector3(0.14, 0.24, 0.14), Color("#FCE06A"))


static func _build_diy_workbench(root: Node3D) -> void:
	# Headless sculpted carpenter workbench fallback (minY == 0.0, butcher-block top, front vise, pegboard tools & lower toolbox)
	for sx in [-0.78, 0.78]:
		for sz in [-0.31, 0.31]:
			_add_m7_petal_box(root, Vector3(sx, 0.03, sz), Vector3(0.16, 0.06, 0.16), Color("#4D5366"))
			_add_m7_petal_box(root, Vector3(sx, 0.49, sz), Vector3(0.136, 0.86, 0.136), Color("#694C42"))
	_add_m7_petal_box(root, Vector3(0.0, 0.28, 0.0), Vector3(1.52, 0.05, 0.64), Color("#C99862"))
	_add_m7_petal_box(root, Vector3(0.39, 0.41, 0.03), Vector3(0.48, 0.22, 0.25), Color("#D26563"), Vector3(0.0, -8.0, 0.0))
	_add_m7_petal_box(root, Vector3(0.0, 0.98, 0.0), Vector3(1.86, 0.12, 0.86), Color("#C99862"))
	_add_m7_petal_box(root, Vector3(-0.52, 0.96, 0.53), Vector3(0.36, 0.13, 0.14), Color("#676F82"))
	_add_m7_cyl(root, Vector3(-0.52, 0.96, 0.59), 0.02, 0.02, 0.28, Color("#E6C490"), Vector3(0.0, 0.0, 62.0), 8)
	for sx2 in [-0.855, 0.855]:
		_add_m7_petal_box(root, Vector3(sx2, 1.43, -0.39), Vector3(0.10, 0.78, 0.09), Color("#694C42"))
	_add_m7_petal_box(root, Vector3(0.0, 1.44, -0.40), Vector3(1.62, 0.64, 0.05), Color("#B8A894"))
	_add_m7_petal_box(root, Vector3(0.0, 1.84, -0.37), Vector3(1.88, 0.05, 0.16), Color("#9D6040"))
	_add_m7_petal_box(root, Vector3(-0.50, 1.42, -0.33), Vector3(0.11, 0.36, 0.03), Color("#94A0B0"), Vector3(0.0, 0.0, -10.0))
	_add_m7_cyl(root, Vector3(-0.02, 1.43, -0.33), 0.022, 0.026, 0.42, Color("#E6C490"), Vector3.ZERO, 8)
	_add_m7_petal_box(root, Vector3(-0.01, 1.61, -0.33), Vector3(0.22, 0.07, 0.06), Color("#4D5366"))
	_add_m7_petal_box(root, Vector3(0.40, 1.05, 0.06), Vector3(0.56, 0.02, 0.40), Color("#5E7EB2"), Vector3(0.0, -7.0, 0.0))


static func _build_nook_terminal(root: Node3D) -> void:
	_add_box(root, Vector3(0.0, 0.08, 0.0), Vector3(0.92, 0.16, 0.78), Color(0.54, 0.50, 0.44))
	_add_box(root, Vector3(0.0, 0.92, 0.0), Vector3(0.82, 1.54, 0.66), Color(0.89, 0.85, 0.76))
	_add_box(root, Vector3(0.0, 1.28, 0.32), Vector3(0.66, 0.54, 0.10), Color(0.35, 0.33, 0.29))
	_add_box(root, Vector3(0.0, 1.28, 0.34), Vector3(0.56, 0.42, 0.12), Color(0.42, 0.82, 0.62), Vector3.ZERO, true)
	_add_box(root, Vector3(0.0, 0.86, 0.36), Vector3(0.58, 0.14, 0.22), Color(0.94, 0.91, 0.84), Vector3(0.35, 0.0, 0.0))
	_add_box(root, Vector3(0.0, 1.74, 0.02), Vector3(0.90, 0.16, 0.78), Color(0.38, 0.66, 0.50))


static func _build_bulletin_board(root: Node3D) -> void:
	for sx in [-0.52, 0.52]:
		_add_box(root, Vector3(sx, 0.76, 0.0), Vector3(0.14, 1.52, 0.14), Color(0.54, 0.37, 0.24))
	_add_box(root, Vector3(0.0, 1.18, 0.0), Vector3(1.16, 0.78, 0.12), Color(0.62, 0.44, 0.28))
	_add_box(root, Vector3(0.0, 1.18, 0.04), Vector3(1.00, 0.64, 0.08), Color(0.86, 0.76, 0.58))
	_add_box(root, Vector3(-0.24, 1.22, 0.09), Vector3(0.30, 0.34, 0.03), Color(0.98, 0.96, 0.88))
	_add_box(root, Vector3(0.18, 1.16, 0.09), Vector3(0.32, 0.30, 0.03), Color(0.96, 0.90, 0.76))
	_add_box(root, Vector3(0.0, 1.68, 0.0), Vector3(1.36, 0.18, 0.48), Color(0.76, 0.44, 0.32))


static func _build_island_flagpole_thumb(root: Node3D) -> void:
	_add_box(root, Vector3(0.0, 0.14, 0.0), Vector3(0.56, 0.28, 0.56), Color(0.68, 0.65, 0.58))
	_add_box(root, Vector3(0.0, 1.55, 0.0), Vector3(0.12, 2.85, 0.12), Color(0.64, 0.46, 0.30))
	_add_box(root, Vector3(0.0, 3.04, 0.0), Vector3(0.22, 0.22, 0.22), Color(0.90, 0.74, 0.34))
	_add_box(root, Vector3(0.68, 2.48, 0.0), Vector3(1.28, 0.84, 0.06), Color(0.45, 0.76, 0.50))
	_add_box(root, Vector3(0.68, 2.48, 0.04), Vector3(0.46, 0.46, 0.04), Color(0.96, 0.90, 0.62))


static func _build_stone_piece(root: Node3D, is_table: bool) -> void:
	if is_table:
		# Wide heavy carved stone table (~1.02 x 0.62 x 0.92 m, minY == 0.0)
		_add_box(root, Vector3(0.0, 0.05, 0.0), Vector3(0.60, 0.10, 0.56), Color("#706E6A"))
		_add_box(root, Vector3(0.0, 0.29, 0.0), Vector3(0.46, 0.38, 0.44), Color("#807E78"))
		_add_box(root, Vector3(0.0, 0.55, 0.0), Vector3(1.02, 0.14, 0.92), Color("#A6A49E"))
	else:
		# Compact octagonal carved stone stool (~0.52 x 0.42 x 0.52 m, minY == 0.0)
		_add_m7_cyl(root, Vector3(0.0, 0.04, 0.0), 0.22, 0.24, 0.08, Color("#706E6A"), Vector3.ZERO, 8)
		_add_m7_cyl(root, Vector3(0.0, 0.19, 0.0), 0.17, 0.19, 0.22, Color("#807E78"), Vector3.ZERO, 8)
		_add_m7_cyl(root, Vector3(0.0, 0.36, 0.0), 0.26, 0.25, 0.12, Color("#9E9C96"), Vector3.ZERO, 10)


static func _build_hay_bed(root: Node3D) -> void:
	# Rustic timber-framed golden straw single bed (~1.16 x 0.64 x 1.78 m, minY == 0.0)
	var wood_dk := Color("#744E34")
	var wood_mid := Color("#966642")
	for sx in [-0.52, 0.52]:
		for sz in [-0.82, 0.82]:
			var ph := 0.62 if sz < 0.0 else 0.42
			_add_m7_cyl(root, Vector3(sx, ph * 0.5, sz), 0.055, 0.06, ph, wood_dk, Vector3.ZERO, 8)
	_add_box(root, Vector3(0.0, 0.18, 0.0), Vector3(1.10, 0.12, 1.70), wood_mid)
	_add_box(root, Vector3(0.0, 0.48, -0.82), Vector3(1.04, 0.16, 0.07), wood_mid)
	# Layered golden straw mattress + side straw bundles + woven linen bolster pillow
	_add_box(root, Vector3(0.0, 0.33, 0.03), Vector3(1.02, 0.22, 1.58), Color("#CFAF5E"))
	_add_box(root, Vector3(0.0, 0.41, 0.10), Vector3(0.96, 0.10, 1.38), Color("#DFC272"))
	for ti in range(4):
		var tz := -0.46 + float(ti) * 0.34
		_add_box(root, Vector3(0.0, 0.37, tz), Vector3(1.06, 0.08, 0.18), Color("#E6CC80") if ti % 2 == 0 else Color("#C2A050"), Vector3(0.0, 0.03 if ti % 2 == 0 else -0.03, 0.0))
	_add_m7_cyl(root, Vector3(0.0, 0.49, -0.58), 0.10, 0.10, 0.82, Color("#EDE2C8"), Vector3(0.0, 0.0, 90.0), 10)


static func _build_brick_oven(root: Node3D) -> void:
	_add_box(root, Vector3(0.0, 0.26, 0.0), Vector3(0.68, 0.52, 0.56), Color("#B45E48"))
	_add_box(root, Vector3(0.0, 0.56, -0.04), Vector3(0.56, 0.22, 0.46), Color("#9E4E3C"))
	_add_box(root, Vector3(0.0, 0.74, -0.14), Vector3(0.20, 0.28, 0.20), Color("#8C4434"))
	_add_box(root, Vector3(0.0, 0.28, 0.29), Vector3(0.28, 0.22, 0.05), Color("#F08A48"))


static func _build_fence(root: Node3D, is_stone: bool) -> void:
	if is_stone:
		_add_box(root, Vector3(0.0, 0.24, 0.0), Vector3(0.84, 0.44, 0.22), Color("#8E8C86"))
		_add_box(root, Vector3(-0.26, 0.36, 0.02), Vector3(0.24, 0.22, 0.24), Color("#A2A09A"))
		_add_box(root, Vector3(0.24, 0.20, 0.02), Vector3(0.26, 0.20, 0.24), Color("#7C7A74"))
	else:
		for sx in [-0.30, 0.0, 0.30]:
			_add_box(root, Vector3(sx, 0.32, 0.0), Vector3(0.12, 0.60, 0.10), Color("#B88652"))
		_add_box(root, Vector3(0.0, 0.42, 0.0), Vector3(0.76, 0.09, 0.08), Color("#CCA06C"))
		_add_box(root, Vector3(0.0, 0.20, 0.0), Vector3(0.76, 0.09, 0.08), Color("#CCA06C"))


static func _build_fish(root: Node3D, item_id: String, fdef: Dictionary, variant_override: String = "", item_meta: Dictionary = {}) -> void:
	var c := Color.html(String(fdef.get("color", "#7CA4B4")))
	var v_key := variant_override.strip_edges().to_lower()
	if v_key.is_empty():
		v_key = String(item_meta.get("pattern_variant", "normal")).strip_edges().to_lower()
	var color_shift := float(item_meta.get("color_shift", 0.0))
	if absf(color_shift) > 0.001:
		c = Color.from_hsv(fposmod(c.h + color_shift, 1.0), clampf(c.s, 0.15, 0.85), clampf(c.v, 0.25, 0.94))
	# Apply ValleyFishGenerator 5-variant palette remaps (albino/melanistic/gold/spotted) visibly in 3D!
	match v_key:
		"albino":
			c = Color("#F2ECE2")
		"melanistic":
			c = Color("#3D4250")
		"gold":
			c = Color("#EAC24E")
	var belly := Color("#F9E0DA") if v_key == "albino" else (Color("#667084") if v_key == "melanistic" else (Color("#FBF0C4") if v_key == "gold" else c.lightened(0.32)))
	var fin := Color("#E48E82") if v_key == "albino" else (Color("#525A6B") if v_key == "melanistic" else (Color("#D68E32") if v_key == "gold" else c.darkened(0.18)))
	var body_sc := clampf(float(item_meta.get("body_scale_ratio", 1.0)), 0.84, 1.18)
	var fin_sc := clampf(float(item_meta.get("fin_scale_ratio", 1.0)), 0.84, 1.24)
	var shadow := int(fdef.get("shadow", 2))
	if item_id == "fish_frog":
		_add_sphere(root, Vector3(0.0, 0.20, 0.0), 0.24 * body_sc, c)
		_add_sphere(root, Vector3(-0.12, 0.38, 0.14), 0.08, Color("#EAE6D4"))
		_add_sphere(root, Vector3(0.12, 0.38, 0.14), 0.08, Color("#EAE6D4"))
		_add_box(root, Vector3(-0.22, 0.10, -0.10), Vector3(0.18, 0.10, 0.22) * fin_sc, fin)
		_add_box(root, Vector3(0.22, 0.10, -0.10), Vector3(0.18, 0.10, 0.22) * fin_sc, fin)
		return
	if item_id == "fish_crawfish":
		_add_box(root, Vector3(0.0, 0.18, 0.0), Vector3(0.56, 0.16, 0.22) * body_sc, c)
		_add_box(root, Vector3(0.34, 0.18, 0.14), Vector3(0.22, 0.10, 0.12) * fin_sc, fin, Vector3(0.0, -0.3, 0.0))
		_add_box(root, Vector3(0.34, 0.18, -0.14), Vector3(0.22, 0.10, 0.12) * fin_sc, fin, Vector3(0.0, 0.3, 0.0))
		return
	var len_x := (0.54 if shadow <= 2 else (0.68 if shadow <= 4 else 0.84)) * body_sc
	var h_y := (0.28 if shadow <= 3 else 0.34) * body_sc
	if item_id == "fish_oarfish":
		len_x = 0.92 * body_sc; h_y = 0.16 * body_sc
	# Graceful sculpted 3D fish: tapered oval torso + bright belly + forked V-tail + dorsal/pectoral fins + white-ring eye!
	var torso := MeshInstance3D.new()
	var sm := SphereMesh.new(); sm.radius = 0.24; sm.height = 0.48; sm.radial_segments = 12; sm.rings = 8
	torso.mesh = sm
	torso.position = Vector3(0.08, 0.28, 0.0)
	torso.scale = Vector3(len_x / 0.46, h_y / 0.44, 0.46 * body_sc)
	var mt := StandardMaterial3D.new()
	mt.albedo_color = Color(maxf(c.r, 0.16), maxf(c.g, 0.12), maxf(c.b, 0.12))
	mt.roughness = 0.72 if v_key == "gold" else 0.80
	torso.material_override = mt
	root.add_child(torso)
	# Lighter curved belly stripe
	var b_mi := MeshInstance3D.new()
	b_mi.mesh = sm
	b_mi.position = Vector3(0.08, 0.22, 0.0)
	b_mi.scale = Vector3(len_x / 0.56, h_y / 0.72, 0.48 * body_sc)
	var mb := StandardMaterial3D.new()
	mb.albedo_color = Color(maxf(belly.r, 0.18), maxf(belly.g, 0.14), maxf(belly.b, 0.14))
	mb.roughness = 0.84
	b_mi.material_override = mb
	root.add_child(b_mi)
	# Spotted variant dorsal dappled stars!
	if v_key == "spotted":
		var spot_c := Color("#FAF2DA")
		for sx in [-0.08, 0.06, 0.18]:
			_add_sphere(root, Vector3(sx, 0.34, 0.095 * body_sc), 0.038, spot_c)
			_add_sphere(root, Vector3(sx, 0.34, -0.095 * body_sc), 0.038, spot_c)
	# Forked upper & lower tail lobes (scaled by procedural fin_scale_ratio!)
	var tail_x := 0.08 - len_x * 0.56
	_add_box(root, Vector3(tail_x, 0.36, 0.0), Vector3(0.24 * fin_sc, 0.14 * fin_sc, 0.06), fin, Vector3(0.0, 0.0, 0.48))
	_add_box(root, Vector3(tail_x, 0.20, 0.0), Vector3(0.24 * fin_sc, 0.14 * fin_sc, 0.06), fin, Vector3(0.0, 0.0, -0.48))
	# Side pectoral fins
	_add_box(root, Vector3(0.10, 0.24, 0.14 * body_sc), Vector3(0.18 * fin_sc, 0.10 * fin_sc, 0.05), fin, Vector3(0.35, -0.45, 0.0))
	_add_box(root, Vector3(0.10, 0.24, -0.14 * body_sc), Vector3(0.18 * fin_sc, 0.10 * fin_sc, 0.05), fin, Vector3(-0.35, 0.45, 0.0))
	if shadow == 7 or item_id == "fish_great_white_shark":
		_add_box(root, Vector3(0.04, 0.48, 0.0), Vector3(0.20 * fin_sc, 0.26 * fin_sc, 0.06), fin, Vector3(0.0, 0.0, 0.28))
	else:
		_add_box(root, Vector3(0.02, 0.43, 0.0), Vector3(len_x * 0.40, 0.14 * fin_sc, 0.06), fin, Vector3(0.0, 0.0, 0.15))
	# Bright white-ringed pixel eyes on both sides
	_add_sphere(root, Vector3(0.08 + len_x * 0.32, 0.33, 0.10 * body_sc), 0.062, Color("#F8F4EA"))
	_add_sphere(root, Vector3(0.08 + len_x * 0.34, 0.33, 0.12 * body_sc), 0.036, Color("#2F2826"))
	_add_sphere(root, Vector3(0.08 + len_x * 0.32, 0.33, -0.10 * body_sc), 0.062, Color("#F8F4EA"))
	_add_sphere(root, Vector3(0.08 + len_x * 0.34, 0.33, -0.12 * body_sc), 0.036, Color("#2F2826"))


static func _build_assessed_fossil(root: Node3D, item_id: String, fdef: Dictionary) -> void:
	# Warm ivory bone sculpture mounted on museum walnut plinth
	_add_box(root, Vector3(0.0, 0.06, 0.0), Vector3(0.68, 0.10, 0.50), Color("#6E4F38"))
	var bone := Color("#F0E6D2")
	var bone_sh := Color("#D6C6AA")
	if item_id == "fossil_amber":
		_add_sphere(root, Vector3(0.0, 0.30, 0.0), 0.24, Color("#E49E38"))
		_add_box(root, Vector3(0.0, 0.30, 0.14), Vector3(0.10, 0.10, 0.06), Color("#5E3824"))
	elif "skull" in item_id:
		_add_box(root, Vector3(0.04, 0.34, 0.0), Vector3(0.54, 0.30, 0.34), bone)
		_add_box(root, Vector3(0.22, 0.24, 0.0), Vector3(0.30, 0.14, 0.26), bone_sh)
		_add_box(root, Vector3(0.04, 0.38, 0.17), Vector3(0.12, 0.10, 0.04), Color("#4A3A32"))
		if "tricera" in item_id:
			_add_box(root, Vector3(-0.22, 0.44, 0.0), Vector3(0.10, 0.36, 0.44), bone_sh, Vector3(0.0, 0.0, 0.25))
		elif "mammoth" in item_id:
			_add_box(root, Vector3(0.32, 0.28, 0.14), Vector3(0.34, 0.08, 0.08), bone, Vector3(0.0, 0.2, 0.45))
			_add_box(root, Vector3(0.32, 0.28, -0.14), Vector3(0.34, 0.08, 0.08), bone, Vector3(0.0, -0.2, 0.45))
	elif "tail" in item_id:
		for i in range(4):
			var s := 0.20 - float(i) * 0.03
			_add_box(root, Vector3(-0.24 + float(i) * 0.16, 0.24 + float(i) * 0.03, 0.0), Vector3(0.14, s, s), bone)
	elif "torso" in item_id or "chest" in item_id or "pelvis" in item_id:
		_add_box(root, Vector3(0.0, 0.36, 0.0), Vector3(0.54, 0.12, 0.14), bone)
		for rx in [-0.18, 0.0, 0.18]:
			_add_box(root, Vector3(rx, 0.24, 0.0), Vector3(0.08, 0.28, 0.34), bone_sh)
	else:
		_add_sphere(root, Vector3(0.0, 0.28, 0.0), 0.24, bone_sh)
		_add_box(root, Vector3(0.0, 0.30, 0.18), Vector3(0.24, 0.18, 0.10), bone, Vector3(0.0, 0.0, 0.4))
	var _unused := fdef


static func _build_turnip(root: Node3D, spoiled: bool, catalog: ValleyCatalog = null) -> void:
	IslePlant3DScript.build_turnip(root, spoiled, catalog)


static func _build_custom_kit(root: Node3D, catalog: ValleyCatalog = null) -> void:
	## Carbon Craft: Wooden Paint Caddy + Coral/Teal Paint Cans + Angled Red-Tip Paintbrush!
	if catalog != null:
		var ctx := UgcProceduralAssetBuilder.BuildCtx.new(catalog)
		UgcProceduralAssetBuilder.add_chamfer_box(ctx, Vector3(0.62, 0.26, 0.42), Vector3(0.0, 0.13, 0.0), "wood_oak", 0.02)
		UgcProceduralAssetBuilder.add_chamfer_box(ctx, Vector3(0.56, 0.16, 0.07), Vector3(0.0, 0.34, 0.0), "wood_cedar", 0.015)
		UgcProceduralAssetBuilder.add_chamfer_box(ctx, Vector3(0.42, 0.06, 0.08), Vector3(0.0, 0.45, 0.0), "wood_dark", 0.012)
		UgcProceduralAssetBuilder.add_tapered_limb(ctx, 0.11, 0.11, Vector3(-0.14, 0.22, 0.07), Vector3(-0.14, 0.40, 0.07), "wall_cream", 8)
		UgcProceduralAssetBuilder.add_tapered_limb(ctx, 0.10, 0.10, Vector3(-0.14, 0.39, 0.07), Vector3(-0.14, 0.43, 0.07), "fabric_coral", 8)
		UgcProceduralAssetBuilder.add_tapered_limb(ctx, 0.10, 0.10, Vector3(0.14, 0.22, 0.07), Vector3(0.14, 0.38, 0.07), "wall_cream", 8)
		UgcProceduralAssetBuilder.add_tapered_limb(ctx, 0.09, 0.09, Vector3(0.14, 0.37, 0.07), Vector3(0.14, 0.41, 0.07), "fabric_teal", 8)
		UgcProceduralAssetBuilder.add_tapered_limb(ctx, 0.030, 0.024, Vector3(0.04, 0.24, -0.06), Vector3(0.24, 0.64, -0.02), "wood_dark", 6)
		UgcProceduralAssetBuilder.add_tapered_limb(ctx, 0.048, 0.014, Vector3(0.24, 0.64, -0.02), Vector3(0.30, 0.78, 0.0), "roof_berry_red", 6)
		var am := ArrayMesh.new()
		if int(ctx.counts["palette"]) > 0:
			(ctx.sts["palette"] as SurfaceTool).commit(am)
			am.surface_set_material(0, catalog.get_surface_material("palette", "warm", {}, false))
		var mi := MeshInstance3D.new()
		mi.mesh = am
		root.add_child(mi)
		return
	_add_box(root, Vector3(0.0, 0.14, 0.0), Vector3(0.60, 0.26, 0.40), Color("#C99862"))
	_add_box(root, Vector3(0.0, 0.38, 0.0), Vector3(0.46, 0.07, 0.08), Color("#7D513B"))
	_add_box(root, Vector3(-0.14, 0.30, 0.06), Vector3(0.20, 0.22, 0.20), Color("#F4EDE0"))
	_add_box(root, Vector3(-0.14, 0.42, 0.06), Vector3(0.18, 0.05, 0.18), Color("#EE895C"))
	_add_box(root, Vector3(0.14, 0.30, 0.06), Vector3(0.18, 0.20, 0.18), Color("#F4EDE0"))
	_add_box(root, Vector3(0.14, 0.41, 0.06), Vector3(0.16, 0.05, 0.16), Color("#68AEA8"))
	_add_box(root, Vector3(0.16, 0.48, -0.06), Vector3(0.06, 0.46, 0.06), Color("#6E4832"), Vector3(0.0, 0.0, -0.45))
	_add_box(root, Vector3(0.26, 0.68, -0.06), Vector3(0.09, 0.14, 0.09), Color("#D8524A"), Vector3(0.0, 0.0, -0.45))


static func _build_ticket(root: Node3D, is_bell: bool) -> void:
	var bg := Color("#F4D468") if is_bell else Color("#74C498")
	var stripe := Color("#D8584C") if is_bell else Color("#F8F2E4")
	_add_box(root, Vector3(0.0, 0.28, 0.0), Vector3(0.74, 0.40, 0.08), bg, Vector3(-0.18, 0.22, 0.0))
	_add_box(root, Vector3(0.0, 0.32, 0.05), Vector3(0.66, 0.12, 0.04), stripe, Vector3(-0.18, 0.22, 0.0))


static func _build_wrapping_paper(root: Node3D) -> void:
	_add_box(root, Vector3(0.0, 0.34, 0.0), Vector3(0.24, 0.68, 0.24), Color("#E88E9A"), Vector3(0.0, 0.3, -0.35))
	_add_box(root, Vector3(0.0, 0.34, 0.0), Vector3(0.26, 0.12, 0.26), Color("#F6E098"), Vector3(0.0, 0.3, -0.35))


static func _build_seed_or_sapling(root: Node3D, item_id: String, item_meta: Dictionary = {}, catalog: ValleyCatalog = null) -> void:
	IslePlant3DScript.build_sapling_or_seed(root, item_id, item_meta, {}, catalog)


static func _build_kitchen_stove(root: Node3D) -> void:
	_add_box(root, Vector3(0.0, 0.32, 0.0), Vector3(0.70, 0.62, 0.54), Color("#586874"))
	_add_box(root, Vector3(0.0, 0.65, 0.0), Vector3(0.72, 0.06, 0.56), Color("#3E464E"))
	_add_box(root, Vector3(0.0, 0.26, 0.28), Vector3(0.48, 0.32, 0.04), Color("#86949E"))
	_add_sphere(root, Vector3(-0.16, 0.72, 0.0), 0.12, Color("#D86852"))


static func _build_sofa(root: Node3D) -> void:
	_add_box(root, Vector3(0.0, 0.20, 0.04), Vector3(0.84, 0.28, 0.48), Color("#E8CEAE"))
	_add_box(root, Vector3(0.0, 0.44, -0.16), Vector3(0.84, 0.36, 0.16), Color("#DFC09C"))
	_add_box(root, Vector3(-0.36, 0.34, 0.02), Vector3(0.14, 0.28, 0.50), Color("#D4B48E"))
	_add_box(root, Vector3(0.36, 0.34, 0.02), Vector3(0.14, 0.28, 0.50), Color("#D4B48E"))


static func _build_wardrobe(root: Node3D) -> void:
	_add_box(root, Vector3(0.0, 0.44, 0.0), Vector3(0.64, 0.86, 0.38), Color("#A6764A"))
	_add_box(root, Vector3(-0.14, 0.46, 0.20), Vector3(0.24, 0.68, 0.04), Color("#B8885C"))
	_add_box(root, Vector3(0.14, 0.46, 0.20), Vector3(0.24, 0.68, 0.04), Color("#B8885C"))


static func _build_record_player(root: Node3D) -> void:
	_add_box(root, Vector3(0.0, 0.18, 0.0), Vector3(0.64, 0.24, 0.52), Color("#7E5640"))
	_add_box(root, Vector3(-0.04, 0.33, 0.0), Vector3(0.42, 0.05, 0.42), Color("#34302E"))
	_add_sphere(root, Vector3(-0.04, 0.36, 0.0), 0.09, Color("#E46854"))


static func _build_rug(root: Node3D) -> void:
	_add_box(root, Vector3(0.0, 0.06, 0.0), Vector3(0.84, 0.07, 0.62), Color("#D48E68"))
	_add_box(root, Vector3(0.0, 0.08, 0.0), Vector3(0.66, 0.06, 0.44), Color("#F2DEC0"))


static func _build_wall_clock(root: Node3D) -> void:
	_add_sphere(root, Vector3(0.0, 0.34, 0.0), 0.30, Color("#B88454"))
	_add_sphere(root, Vector3(0.0, 0.34, 0.06), 0.24, Color("#FAF4E6"))
	_add_box(root, Vector3(0.0, 0.40, 0.29), Vector3(0.04, 0.16, 0.04), Color("#3E322C"))
	_add_box(root, Vector3(0.08, 0.34, 0.29), Vector3(0.14, 0.04, 0.04), Color("#3E322C"))


static func _build_vase(root: Node3D, catalog: ValleyCatalog = null) -> void:
	## Carbon Craft: Tapered Celadon Porcelain Vase + Two Coral Plum Blossom Sprigs!
	if catalog != null:
		var ctx := UgcProceduralAssetBuilder.BuildCtx.new(catalog)
		UgcProceduralAssetBuilder.add_tapered_limb(ctx, 0.13, 0.24, Vector3(0.0, 0.02, 0.0), Vector3(0.0, 0.28, 0.0), "fabric_teal", 10)
		UgcProceduralAssetBuilder.add_tapered_limb(ctx, 0.24, 0.10, Vector3(0.0, 0.28, 0.0), Vector3(0.0, 0.50, 0.0), "fabric_teal", 10)
		UgcProceduralAssetBuilder.add_tapered_limb(ctx, 0.10, 0.13, Vector3(0.0, 0.50, 0.0), Vector3(0.0, 0.62, 0.0), "fabric_teal", 10)
		UgcProceduralAssetBuilder.add_tapered_limb(ctx, 0.022, 0.015, Vector3(0.0, 0.56, 0.0), Vector3(0.20, 0.92, 0.04), "wood_dark", 6)
		UgcProceduralAssetBuilder.add_tapered_limb(ctx, 0.020, 0.014, Vector3(0.0, 0.56, 0.0), Vector3(-0.16, 0.84, -0.04), "wood_dark", 6)
		for bp in [Vector3(0.16, 0.86, 0.06), Vector3(0.22, 0.94, 0.02), Vector3(-0.14, 0.82, -0.02), Vector3(0.08, 0.78, 0.05)]:
			UgcProceduralAssetBuilder.add_chamfer_box(ctx, Vector3(0.11, 0.11, 0.09), bp, "fabric_coral", 0.025)
		var am := ArrayMesh.new()
		if int(ctx.counts["palette"]) > 0:
			(ctx.sts["palette"] as SurfaceTool).commit(am)
			am.surface_set_material(0, catalog.get_surface_material("palette", "warm", {}, false))
		var mi := MeshInstance3D.new()
		mi.mesh = am
		root.add_child(mi)
		return
	_add_sphere(root, Vector3(0.0, 0.26, 0.0), 0.22, Color("#68AEA8"))
	_add_box(root, Vector3(0.0, 0.50, 0.0), Vector3(0.16, 0.24, 0.16), Color("#7CC0BA"))
	_add_box(root, Vector3(0.10, 0.72, 0.0), Vector3(0.04, 0.34, 0.04), Color("#6E4832"), Vector3(0.0, 0.0, -0.35))
	_add_sphere(root, Vector3(0.16, 0.84, 0.02), 0.09, Color("#E5816E"))
	_add_sphere(root, Vector3(-0.10, 0.76, -0.02), 0.08, Color("#F9B7A2"))


static func _add_box(parent: Node3D, pos: Vector3, sz: Vector3, col: Color, rot: Vector3 = Vector3.ZERO, emissive: bool = false) -> void:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = sz
	mi.mesh = bm
	mi.position = pos
	mi.rotation = rot
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(maxf(col.r, 0.16), maxf(col.g, 0.12), maxf(col.b, 0.12))
	m.roughness = 0.85
	if emissive:
		m.emission_enabled = true
		m.emission = m.albedo_color
		m.emission_energy_multiplier = 0.72
	mi.material_override = m
	parent.add_child(mi)


static func _add_sphere(parent: Node3D, pos: Vector3, radius: float, col: Color) -> void:
	var mi := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = radius
	sm.height = radius * 2.0
	sm.radial_segments = 10
	sm.rings = 6
	mi.mesh = sm
	mi.position = pos
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(maxf(col.r, 0.16), maxf(col.g, 0.12), maxf(col.b, 0.12))
	m.roughness = 0.82
	mi.material_override = m
	parent.add_child(mi)


static func _add_cyl(parent: Node3D, pos: Vector3, r_bot: float, r_top: float, height: float, col: Color) -> void:
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.bottom_radius = r_bot
	cm.top_radius = r_top
	cm.height = height
	cm.radial_segments = 10
	cm.rings = 1
	mi.mesh = cm
	mi.position = pos
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(maxf(col.r, 0.16), maxf(col.g, 0.12), maxf(col.b, 0.12))
	m.roughness = 0.84
	mi.material_override = m
	parent.add_child(mi)


static func _build_tailor_kit(root: Node3D) -> void:
	_add_box(root, Vector3(0.0, 0.22, 0.0), Vector3(0.66, 0.36, 0.50), Color("#D26563"))
	_add_box(root, Vector3(0.0, 0.22, 0.0), Vector3(0.70, 0.10, 0.14), Color("#FAF4E6"))
	_add_box(root, Vector3(0.0, 0.44, 0.0), Vector3(0.42, 0.06, 0.08), Color("#EAC465"), Vector3(0.0, 0.48, 0.0))
	_add_box(root, Vector3(0.0, 0.44, 0.0), Vector3(0.42, 0.06, 0.08), Color("#EAC465"), Vector3(0.0, -0.48, 0.0))


static func _build_wetsuit_item(root: Node3D, is_leaf: bool) -> void:
	var main_c := Color("#5E9D89") if is_leaf else Color("#4879A6")
	var acc_c := Color("#A8E098") if is_leaf else Color("#FAF6EE")
	_add_box(root, Vector3(0.0, 0.46, 0.0), Vector3(0.42, 0.48, 0.14), main_c)
	_add_box(root, Vector3(-0.28, 0.56, 0.0), Vector3(0.18, 0.22, 0.12), main_c, Vector3(0.0, 0.0, 0.32))
	_add_box(root, Vector3(0.28, 0.56, 0.0), Vector3(0.18, 0.22, 0.12), main_c, Vector3(0.0, 0.0, -0.32))
	_add_box(root, Vector3(-0.11, 0.14, 0.0), Vector3(0.16, 0.24, 0.12), main_c)
	_add_box(root, Vector3(0.11, 0.14, 0.0), Vector3(0.16, 0.24, 0.12), main_c)
	if is_leaf:
		_add_sphere(root, Vector3(0.0, 0.48, 0.08), 0.11, acc_c)
	else:
		for sy in [0.34, 0.46, 0.58]:
			_add_box(root, Vector3(0.0, sy, 0.0), Vector3(0.44, 0.05, 0.15), acc_c)


static func _build_pearl(root: Node3D) -> void:
	_add_cyl(root, Vector3(0.0, 0.06, 0.0), 0.28, 0.22, 0.08, Color("#8EB8C8"))
	_add_sphere(root, Vector3(0.0, 0.26, 0.0), 0.20, Color("#FAF6EE"))
	_add_sphere(root, Vector3(-0.06, 0.33, 0.10), 0.06, Color("#FFFDF8"))


static func _build_star_fragment(root: Node3D, kind: String) -> void:
	var main_c := Color("#F5D45E") if kind == "normal" else (Color("#FAF2D6") if kind == "large" else Color("#B498D6"))
	var sc := 1.32 if kind == "large" else 1.0
	_add_sphere(root, Vector3(0.0, 0.26 * sc, 0.0), 0.17 * sc, main_c)
	var pts := 6 if kind == "large" else 5
	for i in range(pts):
		var a := float(i) * TAU / float(pts)
		var mi := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.bottom_radius = 0.092 * sc
		cm.top_radius = 0.028 * sc
		cm.height = 0.19 * sc
		cm.radial_segments = 8
		mi.mesh = cm
		mi.position = Vector3(cos(a) * 0.19 * sc, 0.26 * sc, sin(a) * 0.19 * sc)
		mi.rotation = Vector3(0.0, -a, -PI * 0.5)
		var m := StandardMaterial3D.new()
		m.albedo_color = main_c
		m.emission_enabled = true
		m.emission = main_c
		m.emission_energy_multiplier = 0.35 if kind == "large" else 0.22
		mi.material_override = m
		root.add_child(mi)
	_add_cyl(root, Vector3(0.0, 0.42 * sc, 0.0), 0.08 * sc, 0.025 * sc, 0.14 * sc, Color("#FFF2B2"))
	if kind == "zodiac":
		var ring_p := Node3D.new()
		ring_p.position = Vector3(0.0, 0.26, 0.0)
		ring_p.rotation_degrees = Vector3(32.0, 0.0, -18.0)
		for ri in range(8):
			var ra := float(ri) * TAU / 8.0
			_add_box(ring_p, Vector3(cos(ra) * 0.30, 0.0, sin(ra) * 0.30), Vector3(0.22, 0.042, 0.042), Color("#EAC465"), Vector3(0.0, -ra + PI * 0.5, 0.0))
		root.add_child(ring_p)


static func _build_comm_part(root: Node3D, is_rusty: bool) -> void:
	var col := Color("#9B6A4A") if is_rusty else Color("#78A8C8")
	var acc := Color("#6E4B3A") if is_rusty else Color("#EAC465")
	_add_cyl(root, Vector3(0.0, 0.12, 0.0), 0.22, 0.22, 0.10, col)
	for i in range(6):
		var a := float(i) * TAU / 6.0
		_add_box(root, Vector3(cos(a) * 0.24, 0.12, sin(a) * 0.24), Vector3(0.10, 0.10, 0.08), acc, Vector3(0.0, -a, 0.0))
	_add_cyl(root, Vector3(0.0, 0.24, 0.0), 0.06, 0.06, 0.16, acc)


static func _build_star_wand(root: Node3D) -> void:
	_add_cyl(root, Vector3(0.0, 0.34, 0.0), 0.038, 0.032, 0.62, Color("#8E6444"))
	var star_top := Node3D.new()
	star_top.position = Vector3(0.0, 0.50, 0.0)
	star_top.scale = Vector3.ONE * 0.72
	_build_star_fragment(star_top, "normal")
	root.add_child(star_top)


static func _build_starlight_furniture(root: Node3D, item_id: String) -> void:
	match item_id:
		"furn_crescent_chair":
			_add_box(root, Vector3(-0.10, 0.20, 0), Vector3(0.84, 0.40, 0.58), Color("#D89646"))
			_add_box(root, Vector3(-0.10, 0.50, 0.07), Vector3(1.24, 0.20, 0.80), Color("#F8D466"))
			for i in range(11):
				var ang := lerpf(-1.65, 1.85, float(i) / 10.0)
				_add_box(root, Vector3(cos(ang) * 0.84 - 0.12, 0.96 + sin(ang) * 0.84, -0.22), Vector3(0.36, 0.34, 0.42), Color("#F5D45E"), Vector3(0.0, 0.0, ang))
		"furn_nova_light":
			var n_s := Node3D.new()
			n_s.scale = Vector3.ONE * 1.45
			_build_star_fragment(n_s, "large")
			root.add_child(n_s)
		_:
			for i in range(5):
				var sx := (float(i) - 2.0) * 0.18
				var sy := 0.44 - absf(sx) * 0.28
				_add_sphere(root, Vector3(sx, sy, 0.0), 0.09, Color("#F8D466") if i % 2 == 0 else Color("#B498D6"))


static func _build_mermaid_furniture(root: Node3D, item_id: String) -> void:
	var pk := Color("#F2A8BA")
	var tl := Color("#88D4CE")
	var pl := Color("#FAF6EE")
	match item_id:
		"furn_mermaid_bed":
			_add_cyl(root, Vector3(0.0, 0.18, 0.0), 0.58, 0.54, 0.26, pk)
			_add_box(root, Vector3(0.0, 0.54, -0.44), Vector3(0.92, 0.56, 0.16), tl)
			_add_sphere(root, Vector3(0.0, 0.36, -0.22), 0.16, pl)
		"furn_mermaid_vanity":
			_add_box(root, Vector3(0.0, 0.34, 0.0), Vector3(0.86, 0.44, 0.42), tl)
			_add_sphere(root, Vector3(0.0, 0.78, -0.14), 0.26, pk)
			_add_sphere(root, Vector3(0.0, 0.78, -0.10), 0.19, Color("#D8F0FA"))
		"furn_mermaid_shelf":
			_add_box(root, Vector3(0.0, 0.48, 0.0), Vector3(0.68, 0.88, 0.30), pk)
			_add_box(root, Vector3(0.0, 0.34, 0.04), Vector3(0.58, 0.06, 0.28), tl)
			_add_box(root, Vector3(0.0, 0.62, 0.04), Vector3(0.58, 0.06, 0.28), tl)
			_add_sphere(root, Vector3(0.0, 0.74, 0.06), 0.10, pl)
		_:
			_add_cyl(root, Vector3(0.0, 0.08, 0.0), 0.26, 0.20, 0.12, tl)
			_add_box(root, Vector3(0.0, 0.32, -0.14), Vector3(0.42, 0.38, 0.10), pk, Vector3(-0.35, 0.0, 0.0))
			_add_sphere(root, Vector3(0.0, 0.26, 0.04), 0.15, pl)


static func _build_nautical_furniture(root: Node3D, item_id: String) -> void:
	match item_id:
		"furn_harbor_lighthouse":
			_add_cyl(root, Vector3(0.0, 0.26, 0.0), 0.28, 0.22, 0.48, Color("#FAF4E6"))
			_add_cyl(root, Vector3(0.0, 0.56, 0.0), 0.22, 0.17, 0.28, Color("#D45B52"))
			_add_cyl(root, Vector3(0.0, 0.80, 0.0), 0.16, 0.16, 0.22, Color("#FFE49C"))
			_add_cyl(root, Vector3(0.0, 0.98, 0.0), 0.20, 0.04, 0.18, Color("#4879A6"))
		"furn_ship_bottle":
			_add_box(root, Vector3(0.0, 0.08, 0.0), Vector3(0.62, 0.10, 0.28), Color("#7D513B"))
			_add_cyl(root, Vector3(0.0, 0.28, 0.0), 0.18, 0.18, 0.56, Color("#A8DCE8"))
			_add_box(root, Vector3(0.0, 0.34, 0.0), Vector3(0.18, 0.18, 0.06), Color("#FAF4E6"))
		_:
			_add_cyl(root, Vector3(0.0, 0.16, 0.0), 0.28, 0.24, 0.24, Color("#7D513B"))
			_add_cyl(root, Vector3(0.0, 0.34, 0.0), 0.26, 0.26, 0.08, Color("#EAC465"))
			_add_box(root, Vector3(0.0, 0.40, 0.0), Vector3(0.32, 0.04, 0.06), Color("#D45B52"))


static func _build_tailor_prop(root: Node3D, item_id: String) -> void:
	match item_id:
		"furn_tailor_sewing", "furn_tailor_sewing_table":
			_add_box(root, Vector3(0.0, 0.72, 0.0), Vector3(1.28, 0.08, 0.68), Color("#B88454"))
			_add_box(root, Vector3(-0.54, 0.36, 0.0), Vector3(0.08, 0.68, 0.54), Color("#3E383C"))
			_add_box(root, Vector3(0.54, 0.36, 0.0), Vector3(0.08, 0.68, 0.54), Color("#3E383C"))
			_add_box(root, Vector3(0.0, 0.94, 0.0), Vector3(0.52, 0.24, 0.22), Color("#3E383C"))
			_add_cyl(root, Vector3(0.28, 0.94, 0.0), 0.10, 0.10, 0.06, Color("#EAC465"))
			_add_box(root, Vector3(-0.38, 0.58, 0.34), Vector3(0.42, 0.46, 0.06), Color("#498A89"))
		"furn_tailor_rack", "furn_tailor_garment_rack":
			_add_box(root, Vector3(-0.84, 0.80, 0.0), Vector3(0.10, 1.60, 0.46), Color("#C48556"))
			_add_box(root, Vector3(0.84, 0.80, 0.0), Vector3(0.10, 1.60, 0.46), Color("#C48556"))
			_add_box(root, Vector3(0.0, 1.48, 0.0), Vector3(1.76, 0.06, 0.06), Color("#EAC465"))
			var gcols := [Color("#D26563"), Color("#498A89"), Color("#E6B84C"), Color("#8AB4D8")]
			for gi in range(4):
				_add_box(root, Vector3(-0.54 + float(gi) * 0.36, 1.04, 0.0), Vector3(0.28, 0.68, 0.12), gcols[gi])
		"furn_tailor_mannequin":
			_add_cyl(root, Vector3(0.0, 0.06, 0.0), 0.28, 0.24, 0.08, Color("#7D513B"))
			_add_cyl(root, Vector3(0.0, 0.48, 0.0), 0.05, 0.05, 0.82, Color("#6E4B3A"))
			_add_cyl(root, Vector3(0.0, 0.86, 0.0), 0.26, 0.16, 0.42, Color("#D26563"))
			_add_cyl(root, Vector3(0.0, 1.18, 0.0), 0.16, 0.20, 0.32, Color("#FAF4E6"))
			_add_box(root, Vector3(0.0, 1.24, 0.12), Vector3(0.32, 0.10, 0.12), Color("#EAC465"))
			_add_sphere(root, Vector3(0.0, 1.42, 0.0), 0.09, Color("#7D513B"))
		_:
			_add_box(root, Vector3(0.0, 2.66, 0.0), Vector3(1.62, 0.12, 1.50), Color("#6E4B3A"))
			for cx_p in [-0.76, 0.76]:
				for cz_p in [-0.70, 0.70]:
					_add_box(root, Vector3(cx_p, 1.34, cz_p), Vector3(0.10, 2.68, 0.10), Color("#6E4B3A"))
			_add_box(root, Vector3(-0.46, 1.32, 0.68), Vector3(0.56, 2.48, 0.08), Color("#B1474F"))
			_add_box(root, Vector3(0.46, 1.32, 0.68), Vector3(0.56, 2.48, 0.08), Color("#B1474F"))
			_add_box(root, Vector3(0.0, 0.04, 0.0), Vector3(1.36, 0.05, 1.24), Color("#E2AE62"))


static func _build_sea_creature(root: Node3D, item_id: String, idef: Dictionary) -> void:
	var mk := String(idef.get("mesh_kind", "bivalve_fan"))
	var c1 := Color(String(idef.get("color", "#68B4C4")))
	var c2 := Color(String(idef.get("accent", "#FAF4E6")))
	match mk:
		"bivalve_fan":
			_add_cyl(root, Vector3(0.0, 0.18, 0.0), 0.34, 0.30, 0.16, c1)
			for rib in range(-2, 3):
				_add_box(root, Vector3(float(rib) * 0.10, 0.25, 0.04), Vector3(0.05, 0.08, 0.50), c2, Vector3(0.0, float(rib) * 0.18, 0.0))
			_add_box(root, Vector3(0.0, 0.14, -0.28), Vector3(0.32, 0.12, 0.12), c1)
			if item_id == "sea_pearl_oyster":
				_add_sphere(root, Vector3(0.0, 0.26, 0.08), 0.11, Color("#FAF6EE"))
		"star_echino":
			if item_id in ["sea_sea_urchin", "sea_slate_pencil_urchin"]:
				_add_sphere(root, Vector3(0.0, 0.24, 0.0), 0.20, c1)
				var sp_n := 10 if item_id == "sea_slate_pencil_urchin" else 14
				for si in range(sp_n):
					var sa := float(si) * TAU / float(sp_n)
					var sy := 0.24 + (0.12 if si % 2 == 0 else -0.02)
					_add_box(root, Vector3(cos(sa) * 0.24, sy, sin(sa) * 0.24), Vector3(0.24, 0.055 if item_id == "sea_slate_pencil_urchin" else 0.035, 0.055 if item_id == "sea_slate_pencil_urchin" else 0.035), c2, Vector3(0.0, -sa, 0.32))
			elif item_id == "sea_sand_dollar_live":
				_add_cyl(root, Vector3(0.0, 0.10, 0.0), 0.34, 0.32, 0.09, c1)
				for pi in range(5):
					var pa := float(pi) * TAU / 5.0
					_add_box(root, Vector3(cos(pa) * 0.14, 0.15, sin(pa) * 0.14), Vector3(0.16, 0.03, 0.06), c2, Vector3(0.0, -pa, 0.0))
			else:
				_add_sphere(root, Vector3(0.0, 0.16, 0.0), 0.14, c1)
				for ai in range(5):
					var aa := float(ai) * TAU / 5.0
					_add_box(root, Vector3(cos(aa) * 0.22, 0.14, sin(aa) * 0.22), Vector3(0.32, 0.09, 0.12), c1, Vector3(0.0, -aa, 0.0))
					_add_sphere(root, Vector3(cos(aa) * 0.18, 0.20, sin(aa) * 0.18), 0.04, c2)
		"cephalopod":
			_add_sphere(root, Vector3(0.0, 0.42, 0.0), 0.24, c1)
			_add_sphere(root, Vector3(-0.10, 0.38, 0.20), 0.055, Color("#FAF4E6"))
			_add_sphere(root, Vector3(0.10, 0.38, 0.20), 0.055, Color("#FAF4E6"))
			_add_sphere(root, Vector3(-0.10, 0.38, 0.24), 0.028, Color("#352826"))
			_add_sphere(root, Vector3(0.10, 0.38, 0.24), 0.028, Color("#352826"))
			for ti in range(8):
				var ta := float(ti) * TAU / 8.0
				_add_box(root, Vector3(cos(ta) * 0.24, 0.14, sin(ta) * 0.24), Vector3(0.24, 0.08, 0.08), c1 if ti % 2 == 0 else c2, Vector3(0.0, -ta, -0.35))
		"crustacean_crab":
			var leg_scale := 1.45 if item_id == "sea_spider_crab" else 1.0
			_add_box(root, Vector3(0.0, 0.26 * leg_scale, 0.0), Vector3(0.42, 0.18, 0.32), c1)
			_add_box(root, Vector3(-0.26, 0.28 * leg_scale, 0.24), Vector3(0.16, 0.12, 0.18), c2)
			_add_box(root, Vector3(0.26, 0.28 * leg_scale, 0.24), Vector3(0.16, 0.12, 0.18), c2)
			for side in [-1.0, 1.0]:
				for li in range(4):
					var lz := -0.14 + float(li) * 0.10
					_add_box(root, Vector3(side * 0.34 * leg_scale, 0.16 * leg_scale, lz), Vector3(0.32 * leg_scale, 0.055, 0.055), c1, Vector3(0.0, 0.0, -side * 0.45))
		"shrimp_isopod":
			for seg in range(5):
				var sz_f := 1.0 - float(seg) * 0.11
				_add_box(root, Vector3(0.0, 0.22 - float(seg) * 0.015, -0.24 + float(seg) * 0.13), Vector3(0.30 * sz_f, 0.16 * sz_f, 0.12), c1 if seg % 2 == 0 else c2)
			_add_box(root, Vector3(-0.10, 0.24, 0.40), Vector3(0.03, 0.03, 0.28), c2, Vector3(0.0, -0.25, 0.0))
			_add_box(root, Vector3(0.10, 0.24, 0.40), Vector3(0.03, 0.03, 0.28), c2, Vector3(0.0, 0.25, 0.0))
		"nautilus_spiral":
			_add_cyl(root, Vector3(0.0, 0.28, 0.0), 0.28, 0.26, 0.20, c1)
			for st in range(5):
				var sa := float(st) * TAU / 5.0
				_add_box(root, Vector3(cos(sa) * 0.14, 0.38, sin(sa) * 0.14), Vector3(0.22, 0.04, 0.06), c2, Vector3(0.0, -sa, 0.0))
		"flora_grape_kelp":
			if item_id == "sea_grapes":
				for gx in [-0.10, 0.10]:
					_add_cyl(root, Vector3(gx, 0.28, 0.0), 0.03, 0.025, 0.48, c1)
					for gi in range(6):
						var ga := float(gi) * 1.15
						_add_sphere(root, Vector3(gx + cos(ga) * 0.08, 0.14 + float(gi) * 0.07, sin(ga) * 0.08), 0.055, c2 if gi % 2 == 0 else c1)
			elif item_id == "sea_anemone":
				_add_cyl(root, Vector3(0.0, 0.18, 0.0), 0.22, 0.26, 0.28, c1)
				for ti in range(8):
					var ta := float(ti) * TAU / 8.0
					_add_box(root, Vector3(cos(ta) * 0.18, 0.38, sin(ta) * 0.18), Vector3(0.06, 0.22, 0.06), c2, Vector3(sin(ta) * 0.38, 0.0, -cos(ta) * 0.38))
			else:
				_add_box(root, Vector3(-0.08, 0.32, 0.0), Vector3(0.20, 0.56, 0.06), c1, Vector3(0.0, 0.18, 0.14))
				_add_box(root, Vector3(0.10, 0.30, 0.04), Vector3(0.18, 0.50, 0.06), c2, Vector3(0.0, -0.22, -0.16))
		_:
			if item_id == "sea_spotted_garden_eel":
				_add_cyl(root, Vector3(0.0, 0.26, 0.0), 0.075, 0.065, 0.48, c1)
				_add_sphere(root, Vector3(0.06, 0.50, 0.04), 0.085, c1)
				for dy in [0.16, 0.28, 0.40]:
					_add_sphere(root, Vector3(0.0, dy, 0.06), 0.032, c2)
			else:
				_add_sphere(root, Vector3(0.0, 0.42, 0.0), 0.24, c1)
				_add_cyl(root, Vector3(0.0, 0.42, 0.0), 0.14, 0.14, 0.08, c2)
				for ti in range(4):
					var ta := float(ti) * TAU / 4.0
					_add_box(root, Vector3(cos(ta) * 0.12, 0.18, sin(ta) * 0.12), Vector3(0.035, 0.28, 0.035), c2)


static func _build_specimen_trophy(root: Node3D, item_id: String, idef: Dictionary, db: IsleContentDBScript, catalog: ValleyCatalog = null) -> void:
	# Stepped walnut trophy plinth + golden brass nameplate + species-exact specimen:
	# Fish trophies mount crisp 2D pixel fish; Bug trophies mount real sculpted 3D procedural bugs!
	_add_box(root, Vector3(0.0, 0.05, 0.0), Vector3(0.62, 0.10, 0.46), Color("#5E3E2E"))
	_add_box(root, Vector3(0.0, 0.13, 0.0), Vector3(0.52, 0.08, 0.38), Color("#7D543D"))
	_add_box(root, Vector3(0.0, 0.08, 0.235), Vector3(0.26, 0.065, 0.03), Color("#EAC465"))
	_add_cyl(root, Vector3(0.0, 0.24, 0.0), 0.024, 0.030, 0.16, Color("#D8B058"))
	var c_id := String(idef.get("specimen_critter_id", ""))
	if c_id.is_empty():
		if item_id.begins_with("model_fish_"):
			c_id = item_id.substr("model_".length())
		elif item_id.begins_with("model_bug_"):
			c_id = item_id.substr("model_".length())
	if not c_id.is_empty() and db != null and db.has_item(c_id):
		if c_id.begins_with("bug_") or db.get_item_category(c_id) == "bug":
			var sub3d = _bug_3d().build_bug_node(c_id, db.get_bug(c_id), catalog, true)
			sub3d.position = Vector3(0.0, 0.28, 0.0)
			sub3d.scale = Vector3.ONE * 1.15
			root.add_child(sub3d)
			root.set_meta("critter_3d", true)
			root.set_meta("is_specimen_trophy", true)
		else:
			var sub = _critter_sprite_forge().build_world_billboard_node(c_id, db)
			sub.position = Vector3(0.0, 0.24, 0.0)
			root.add_child(sub)
			root.set_meta("critter_2d_billboard", true)
	else:
		_add_sphere(root, Vector3(0.0, 0.34, 0.0), 0.20, Color(String(idef.get("color", "#EAC465"))))


static func _build_lily_of_valley(root: Node3D, is_planted_outdoor: bool = false, catalog: ValleyCatalog = null) -> void:
	## Sculpted 5-Star cliff-edge Lily of the Valley via unified IslePlant3D toon_palette wind-sway pipeline!
	IslePlant3DScript.build_lily_of_valley(root, is_planted_outdoor, catalog)


static func _build_hha_award(root: Node3D, item_id: String) -> void:
	## Carbon M6 §2.3: 7 distinct HHA Awards across 3 unmistakable silhouettes (Pennant, Shield Plaque, Twin-Handle Chalice Trophy).
	if item_id == "hha_pennant":
		_add_box(root, Vector3(0.0, 0.62, 0.0), Vector3(0.66, 0.055, 0.055), Color("#C99862"))
		_add_sphere(root, Vector3(-0.35, 0.62, 0.0), 0.048, Color("#EAC465"))
		_add_sphere(root, Vector3(0.35, 0.62, 0.0), 0.048, Color("#EAC465"))
		_add_box(root, Vector3(-0.11, 0.72, 0.0), Vector3(0.24, 0.025, 0.025), Color("#B58632"), Vector3(0.0, 0.0, 0.68))
		_add_box(root, Vector3(0.11, 0.72, 0.0), Vector3(0.24, 0.025, 0.025), Color("#B58632"), Vector3(0.0, 0.0, -0.68))
		_add_box(root, Vector3(0.0, 0.37, 0.0), Vector3(0.52, 0.44, 0.036), Color("#D26563"))
		_add_box(root, Vector3(-0.15, 0.11, 0.0), Vector3(0.20, 0.22, 0.036), Color("#D26563"), Vector3(0.0, 0.0, -0.28))
		_add_box(root, Vector3(0.15, 0.11, 0.0), Vector3(0.20, 0.22, 0.036), Color("#D26563"), Vector3(0.0, 0.0, 0.28))
		_add_box(root, Vector3(0.0, 0.39, 0.028), Vector3(0.18, 0.14, 0.025), Color("#FAF4E6"))
		_add_box(root, Vector3(0.0, 0.49, 0.028), Vector3(0.22, 0.07, 0.025), Color("#EAC465"))
		return

	var c_main := Color("#B87344")
	var c_hi := Color("#DFA06E")
	var c_dk := Color("#7E482A")
	var c_wood := Color("#6E4B3A")
	if "silver" in item_id:
		c_main = Color("#C4CCD6"); c_hi = Color("#EEF3F8"); c_dk = Color("#7E8896"); c_wood = Color("#583733")
	elif "gold" in item_id:
		c_main = Color("#EAC465"); c_hi = Color("#FFF1B5"); c_dk = Color("#B58632"); c_wood = Color("#943F44")

	if item_id.begins_with("hha_plaque_"):
		_add_box(root, Vector3(0.0, 0.36, -0.02), Vector3(0.56, 0.62, 0.06), c_wood)
		_add_box(root, Vector3(0.0, 0.42, 0.02), Vector3(0.38, 0.34, 0.05), c_main)
		_add_box(root, Vector3(0.0, 0.25, 0.02), Vector3(0.26, 0.26, 0.05), c_main, Vector3(0.0, 0.0, 0.785))
		_add_box(root, Vector3(0.0, 0.40, 0.055), Vector3(0.16, 0.13, 0.025), Color("#FAF4E6"))
		_add_box(root, Vector3(0.0, 0.49, 0.055), Vector3(0.20, 0.06, 0.025), c_hi)
		if "gold" in item_id:
			_add_box(root, Vector3(-0.26, 0.46, 0.025), Vector3(0.14, 0.08, 0.03), c_hi, Vector3(0.0, 0.0, 0.32))
			_add_box(root, Vector3(0.26, 0.46, 0.025), Vector3(0.14, 0.08, 0.03), c_hi, Vector3(0.0, 0.0, -0.32))
		return

	# Twin-handle Chalice Trophy (Bronze / Silver / Gold)
	var t_sc := 0.92 if "bronze" in item_id else (1.0 if "silver" in item_id else 1.12)
	var base_c := Color("#FAF4E6") if "gold" in item_id else c_wood
	_add_box(root, Vector3(0.0, 0.07 * t_sc, 0.0), Vector3(0.38, 0.14, 0.34) * t_sc, base_c)
	_add_box(root, Vector3(0.0, 0.08 * t_sc, 0.175 * t_sc), Vector3(0.22, 0.06, 0.02) * t_sc, c_hi)
	_add_cyl(root, Vector3(0.0, 0.21 * t_sc, 0.0), 0.065 * t_sc, 0.045 * t_sc, 0.16 * t_sc, c_dk)
	_add_cyl(root, Vector3(0.0, 0.41 * t_sc, 0.0), 0.095 * t_sc, 0.185 * t_sc, 0.26 * t_sc, c_main)
	_add_cyl(root, Vector3(0.0, 0.54 * t_sc, 0.0), 0.195 * t_sc, 0.195 * t_sc, 0.035 * t_sc, c_hi)
	# Twin open C-handles
	for side in [-1.0, 1.0]:
		_add_box(root, Vector3(side * 0.21 * t_sc, 0.49 * t_sc, 0.0), Vector3(0.12, 0.035, 0.04) * t_sc, c_hi)
		_add_box(root, Vector3(side * 0.26 * t_sc, 0.40 * t_sc, 0.0), Vector3(0.035, 0.18, 0.04) * t_sc, c_dk)
		_add_box(root, Vector3(side * 0.19 * t_sc, 0.32 * t_sc, 0.0), Vector3(0.12, 0.035, 0.04) * t_sc, c_hi)
	# House & Star crown finial
	_add_box(root, Vector3(0.0, 0.62 * t_sc, 0.0), Vector3(0.14, 0.11, 0.12) * t_sc, c_hi)
	_add_box(root, Vector3(0.0, 0.70 * t_sc, 0.0), Vector3(0.18, 0.06, 0.16) * t_sc, c_main)
	if "gold" in item_id:
		_add_box(root, Vector3(-0.14 * t_sc, 0.22 * t_sc, 0.14 * t_sc), Vector3(0.05, 0.18, 0.02) * t_sc, Color("#E5816E"), Vector3(0.0, 0.0, 0.24))
		_add_box(root, Vector3(0.14 * t_sc, 0.22 * t_sc, 0.14 * t_sc), Vector3(0.05, 0.18, 0.02) * t_sc, Color("#E5816E"), Vector3(0.0, 0.0, -0.24))


static func build_song_cover_image(song_def: Dictionary) -> Image:
	## Procedural 16x16 pastel geometric vinyl sleeve artwork (shared by 3D vinyl models & IsleConcertModal!).
	## Strictly zero #000000 pixels!
	var img := Image.create(16, 16, false, Image.FORMAT_RGBA8)
	var cov: Dictionary = song_def.get("cover", {}) as Dictionary
	var bg := Color.html(String(cov.get("bg", "#EAF3F8")))
	var ca := Color.html(String(cov.get("a", "#68AEA8")))
	var cb := Color.html(String(cov.get("b", "#F08A5D")))
	var bd := Color("#422A2D")
	var motif := String(cov.get("motif", "wave_sun"))
	img.fill(bg)
	for y in range(16):
		for x in range(16):
			if x == 0 or y == 0 or x == 15 or y == 15:
				img.set_pixel(x, y, bd)
				continue
			var draw_a := false
			var draw_b := false
			match motif:
				"wave_sun":
					if (x - 10) * (x - 10) + (y - 5) * (y - 5) <= 6: draw_b = true
					elif y >= 10 + ((x / 2) % 2): draw_a = true
				"wheat":
					if abs(x - (15 - y)) <= 1: draw_a = true
					elif ((x + y) % 4 == 0) and y > 3 and y < 13: draw_b = true
				"flame":
					if abs(x - 8) <= maxi(0, (y - 5) / 2) and y >= 5 and y <= 13: draw_a = true
					if abs(x - 8) <= maxi(0, (y - 8) / 2) and y >= 8 and y <= 12: draw_b = true
				"moon_star":
					if (x - 6) * (x - 6) + (y - 7) * (y - 7) <= 10 and (x - 8) * (x - 8) + (y - 6) * (y - 6) > 8: draw_a = true
					elif (x == 11 and y >= 4 and y <= 8) or (y == 6 and x >= 9 and x <= 13): draw_b = true
				"citrus":
					if (x - 8) * (x - 8) + (y - 9) * (y - 9) <= 22 and y >= 8: draw_a = true
					elif (x == 5 and y == 5) or (x == 11 and y == 4) or (x == 8 and y == 3): draw_b = true
				"tide":
					if y >= 9 + (1 if x % 3 == 0 else 0): draw_a = true
					if y == 9 and x % 2 == 0: draw_b = true
				"pine":
					if abs(x - 8) <= (y - 3) / 2 and y >= 3 and y <= 12: draw_a = true
					elif y == 13 or y == 14: draw_b = true
				"wing":
					if abs((x - 3) - (13 - y)) <= 2 and y >= 5 and y <= 11: draw_b = true
					elif y <= 5 and x >= 8 and x <= 13: draw_a = true
				"lily":
					if x == 5 and y >= 5 and y <= 13: draw_b = true
					elif y == 5 and x >= 5 and x <= 11: draw_b = true
					elif (x in [7, 9, 11]) and (y in [7, 8]): draw_a = true
				"teacup":
					if x >= 4 and x <= 11 and y >= 8 and y <= 12: draw_a = true
					elif (x == 6 or x == 9) and y >= 4 and y <= 6: draw_b = true
				"rain_window":
					if x == 8 or y == 8: draw_a = true
					elif x >= 4 and x <= 12 and y >= 4 and y <= 12: draw_b = true
				_:
					if (x + y) % 6 < 2: draw_a = true
					elif (x + y) % 6 == 3: draw_b = true
			if draw_b:
				img.set_pixel(x, y, cb)
			elif draw_a:
				img.set_pixel(x, y, ca)
	return img


static func _build_music_record(root: Node3D, item_id: String, db: IsleContentDBScript) -> void:
	## Carbon M6 §2.4: Vintage 16x16 pastel geometric record sleeve + warm plum charcoal #2F282A vinyl disc (ZERO pure black!).
	var song_id := item_id.trim_prefix("music_")
	var sdef: Dictionary = db.get_song_def(song_id) if (db != null and db.has_method("get_song_def")) else {}
	var cov_img := build_song_cover_image(sdef)
	var cov_tex := ImageTexture.create_from_image(cov_img)
	# Oak tabletop display easel bar
	_add_box(root, Vector3(0.0, 0.025, 0.0), Vector3(0.56, 0.05, 0.14), Color("#C99862"))
	# Square vintage paper sleeve body + crisp UNSHADED front/back 16x16 pixel artwork quads (zero light washout!)
	_add_box(root, Vector3(-0.06, 0.29, 0.0), Vector3(0.50, 0.50, 0.036), Color("#E8DFC8"))
	var smat := StandardMaterial3D.new()
	smat.albedo_texture = cov_tex
	smat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	smat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	smat.cull_mode = BaseMaterial3D.CULL_DISABLED
	var qm := QuadMesh.new()
	qm.size = Vector2(0.49, 0.49)
	var front_art := MeshInstance3D.new()
	front_art.mesh = qm
	front_art.position = Vector3(-0.06, 0.29, 0.020)
	front_art.material_override = smat
	root.add_child(front_art)
	var back_art := MeshInstance3D.new()
	back_art.mesh = qm
	back_art.position = Vector3(-0.06, 0.29, -0.020)
	back_art.rotation_degrees = Vector3(0.0, 180.0, 0.0)
	back_art.material_override = smat
	root.add_child(back_art)
	# Protruding warm plum charcoal vinyl disc (#2F282A) + groove highlight (#463D40) + accent center label!
	var disc := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.22; cm.bottom_radius = 0.22; cm.height = 0.018; cm.radial_segments = 16
	disc.mesh = cm
	disc.position = Vector3(0.14, 0.29, -0.004)
	disc.rotation_degrees = Vector3(90.0, 0.0, 0.0)
	var dmat := StandardMaterial3D.new()
	dmat.albedo_color = Color("#2F282A")
	dmat.roughness = 0.52
	disc.material_override = dmat
	root.add_child(disc)
	var sheen := MeshInstance3D.new()
	var sm2 := CylinderMesh.new()
	sm2.top_radius = 0.16; sm2.bottom_radius = 0.16; sm2.height = 0.020; sm2.radial_segments = 16
	sheen.mesh = sm2
	sheen.position = Vector3(0.14, 0.29, -0.004)
	sheen.rotation_degrees = Vector3(90.0, 0.0, 0.0)
	var shmat := StandardMaterial3D.new()
	shmat.albedo_color = Color("#463D40")
	shmat.roughness = 0.45
	sheen.material_override = shmat
	root.add_child(sheen)
	var lbl_col := Color.html(String((sdef.get("cover", {}) as Dictionary).get("b", "#F08A5D")))
	var lbl := MeshInstance3D.new()
	var lm := CylinderMesh.new()
	lm.top_radius = 0.075; lm.bottom_radius = 0.075; lm.height = 0.024; lm.radial_segments = 12
	lbl.mesh = lm
	lbl.position = Vector3(0.14, 0.29, -0.004)
	lbl.rotation_degrees = Vector3(90.0, 0.0, 0.0)
	var lmat := StandardMaterial3D.new()
	lmat.albedo_color = lbl_col
	lmat.roughness = 0.72
	lbl.material_override = lmat
	root.add_child(lbl)


# ==============================================================================
# M7 Procedural 3D Models: 8 Mendelian Flowers, 6 Crops (1-3 yields), 9 Gyroids,
# 16 Cooking Prep/Dishes, & Seaside Cafe Drinks/Furniture (Zero Pure Black!)
# ==============================================================================

static func _m7_safe_col(c: Color) -> Color:
	return Color(maxf(c.r, 0.16), maxf(c.g, 0.12), maxf(c.b, 0.12), c.a)


static func _m7_flower_palette(color_key: String) -> Array[Color]:
	## Returns [c_main, c_hi, c_shade] — ZERO pure black (velvet dark plum #46282E for black flowers!).
	match color_key:
		"red": return [Color("#D8524B"), Color("#EE786E"), Color("#9E3436")]
		"yellow": return [Color("#ECC448"), Color("#FCE078"), Color("#C29232")]
		"white": return [Color("#FAF4E6"), Color("#FFFDF8"), Color("#DDD4C2")]
		"orange": return [Color("#EE8A3A"), Color("#F8B264"), Color("#B85A2A")]
		"pink": return [Color("#F094A8"), Color("#FAC0CE"), Color("#C4647C")]
		"purple": return [Color("#9674B8"), Color("#BC9EE0"), Color("#664A88")]
		"blue": return [Color("#4C82C8"), Color("#7EB0EE"), Color("#34568C")]
		"black": return [Color("#46282E"), Color("#683A42"), Color("#331E23")]
		"green": return [Color("#7EC26E"), Color("#A6E08E"), Color("#528C4A")]
		"gold": return [Color("#EAC465"), Color("#FFF3B8"), Color("#B88834")]
	return [Color("#D8524B"), Color("#EE786E"), Color("#9E3436")]


static func _add_m7_petal_box(parent: Node3D, pos: Vector3, sz: Vector3, col: Color, rot_deg: Vector3 = Vector3.ZERO, emissive_col: Color = Color(0, 0, 0, 0), emissive_e: float = 0.0, metallic: float = 0.0) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = sz
	mi.mesh = bm
	mi.position = pos
	mi.rotation_degrees = rot_deg
	var mat := StandardMaterial3D.new()
	mat.albedo_color = _m7_safe_col(col)
	mat.roughness = 0.36 if metallic > 0.1 else 0.78
	mat.metallic = metallic
	if emissive_e > 0.01:
		mat.emission_enabled = true
		mat.emission = emissive_col
		mat.emission_energy_multiplier = emissive_e
	mi.material_override = mat
	parent.add_child(mi)
	return mi


static func _add_m7_cyl(parent: Node3D, pos: Vector3, r_top: float, r_bot: float, h: float, col: Color, rot_deg: Vector3 = Vector3.ZERO, segs: int = 10, metallic: float = 0.0, emissive_col: Color = Color(0, 0, 0, 0), emissive_e: float = 0.0) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = r_top; cm.bottom_radius = r_bot; cm.height = h; cm.radial_segments = segs
	mi.mesh = cm
	mi.position = pos
	mi.rotation_degrees = rot_deg
	var mat := StandardMaterial3D.new()
	mat.albedo_color = _m7_safe_col(col)
	mat.roughness = 0.38 if metallic > 0.1 else 0.80
	mat.metallic = metallic
	if emissive_e > 0.01:
		mat.emission_enabled = true
		mat.emission = _m7_safe_col(emissive_col if emissive_col.a > 0.01 else col)
		mat.emission_energy_multiplier = emissive_e
	mi.material_override = mat
	parent.add_child(mi)
	return mi


static func _add_m7_sphere_scaled(parent: Node3D, pos: Vector3, r: float, sc: Vector3, col: Color, rot_deg: Vector3 = Vector3.ZERO, emissive_col: Color = Color(0, 0, 0, 0), emissive_e: float = 0.0, metallic: float = 0.0) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = r; sm.height = r * 2.0; sm.radial_segments = 10; sm.rings = 6
	mi.mesh = sm
	mi.position = pos
	mi.scale = sc
	mi.rotation_degrees = rot_deg
	var mat := StandardMaterial3D.new()
	mat.albedo_color = _m7_safe_col(col)
	mat.roughness = 0.36 if metallic > 0.1 else 0.76
	mat.metallic = metallic
	if emissive_e > 0.01:
		mat.emission_enabled = true
		mat.emission = emissive_col
		mat.emission_energy_multiplier = emissive_e
	mi.material_override = mat
	parent.add_child(mi)
	return mi


static func _build_mendelian_flower(root: Node3D, item_id: String, item_meta: Dictionary = {}, is_planted_outdoor: bool = false, catalog: ValleyCatalog = null) -> void:
	## 8 organic sculpted Mendelian flower silhouettes + 10 palette-authentic colors + 4 growth stages + wind_sway!
	IslePlant3DScript.build_mendelian_flower(root, item_id, item_meta, is_planted_outdoor, catalog)


static func _build_m7_seed_or_start(root: Node3D, item_id: String, idef: Dictionary, catalog: ValleyCatalog = null) -> void:
	IslePlant3DScript.build_sapling_or_seed(root, item_id, {}, idef, catalog)


static func build_planted_crop_node(crop_type: String, stage: int, yield_count: int, is_watered: bool, produce_id: String = "", is_wilted: bool = false, is_lush: bool = false, catalog: ValleyCatalog = null) -> Node3D:
	## 6 sculpted crops across 4 growth stages + dry/wet/wilted/lush soil & wind-sway foliage + exact 1/2/3 yields!
	return IslePlant3DScript.build_planted_crop(crop_type, stage, yield_count, is_watered, produce_id, is_wilted, is_lush, catalog)


static func _build_ribbed_pumpkin(root: Node3D, pos: Vector3, rad: float, col: Color) -> void:
	for i in range(3):
		_add_m7_sphere_scaled(root, pos, rad, Vector3(1.08, 0.82, 0.76), col, Vector3(0.0, float(i) * 60.0, 0.0))
	_add_m7_cyl(root, pos + Vector3(0.0, rad * 0.85, 0.0), 0.025, 0.042, rad * 0.45, Color("#6E5238"), Vector3(12.0, 0.0, 8.0))


static func _build_harvested_crop(root: Node3D, item_id: String, catalog: ValleyCatalog = null) -> void:
	IslePlant3DScript.build_harvested_crop(root, item_id, catalog)


static func _build_food_prep_bag(root: Node3D, item_id: String) -> void:
	var bag_col := Color("#F5EFE2") if item_id == "food_flour" else (Color("#FAF8F2") if item_id == "food_sugar" else Color("#C8925C"))
	var band_col := Color("#D8A854") if item_id == "food_flour" else (Color("#78B8DC") if item_id == "food_sugar" else Color("#8E4E2E"))
	_add_m7_petal_box(root, Vector3(0.0, 0.20, 0.0), Vector3(0.36, 0.38, 0.24), bag_col)
	_add_m7_petal_box(root, Vector3(0.0, 0.42, 0.0), Vector3(0.28, 0.08, 0.16), bag_col)
	_add_m7_petal_box(root, Vector3(0.0, 0.37, 0.0), Vector3(0.30, 0.045, 0.18), band_col)
	_add_m7_petal_box(root, Vector3(0.0, 0.20, 0.125), Vector3(0.20, 0.14, 0.02), band_col)


static func _build_cooked_dish(root: Node3D, item_id: String) -> void:
	## Carbon §2.4: 13 sculptural plated dishes (zero flat decals, zero pure black!).
	# Ceramic plate or cast-iron skillet base
	var is_pot := item_id in ["dish_carrot_potage", "dish_seafood_ajillo", "dish_veggie_curry", "dish_pine_mushroom_potage", "dish_seafood_chowder"]
	var is_jar := item_id in ["dish_apple_jam", "dish_peach_jelly", "dish_acorn_herb_tea"]
	if is_jar:
		var fill_c := Color("#C95244") if item_id == "dish_apple_jam" else (Color("#8C623E") if item_id == "dish_acorn_herb_tea" else Color("#F6A4B0"))
		_add_m7_cyl(root, Vector3(0.0, 0.18, 0.0), 0.16, 0.15, 0.32, fill_c, Vector3.ZERO, 12)
		_add_m7_cyl(root, Vector3(0.0, 0.36, 0.0), 0.17, 0.17, 0.06, Color("#EAC465"), Vector3.ZERO, 12)
		_add_m7_petal_box(root, Vector3(0.0, 0.18, 0.155), Vector3(0.14, 0.10, 0.02), Color("#FAF4E6"))
		return
	if is_pot:
		var pot_c := Color("#3E424E") if item_id == "dish_seafood_ajillo" else (Color("#B8644A") if item_id == "dish_carrot_potage" else Color("#FAF6EE"))
		_add_m7_cyl(root, Vector3(0.0, 0.10, 0.0), 0.25, 0.21, 0.18, pot_c, Vector3.ZERO, 14)
		_add_m7_petal_box(root, Vector3(-0.27, 0.14, 0.0), Vector3(0.08, 0.04, 0.10), Color("#EAC465"))
		_add_m7_petal_box(root, Vector3(0.27, 0.14, 0.0), Vector3(0.08, 0.04, 0.10), Color("#EAC465"))
	else:
		_add_m7_cyl(root, Vector3(0.0, 0.03, 0.0), 0.28, 0.22, 0.055, Color("#FAF6EE"), Vector3.ZERO, 14)
		_add_m7_cyl(root, Vector3(0.0, 0.055, 0.0), 0.24, 0.24, 0.012, Color("#6888B8"), Vector3.ZERO, 14)

	match item_id:
		"dish_tomato_pasta":
			_add_m7_sphere_scaled(root, Vector3(0.0, 0.12, 0.0), 0.19, Vector3(1.0, 0.65, 1.0), Color("#F2CC68"))
			_add_m7_sphere_scaled(root, Vector3(0.0, 0.18, 0.0), 0.12, Vector3(1.0, 0.55, 1.0), Color("#D44E42"))
			_add_m7_petal_box(root, Vector3(0.04, 0.25, 0.03), Vector3(0.09, 0.025, 0.06), Color("#58A452"), Vector3(0, 24, 15))
		"dish_carrot_potage":
			_add_m7_cyl(root, Vector3(0.0, 0.175, 0.0), 0.22, 0.22, 0.03, Color("#F29C38"), Vector3.ZERO, 12)
			_add_m7_cyl(root, Vector3(0.0, 0.192, 0.0), 0.11, 0.11, 0.015, Color("#FFFBF0"), Vector3.ZERO, 12)
			_add_m7_petal_box(root, Vector3(0.0, 0.205, 0.0), Vector3(0.05, 0.02, 0.05), Color("#58A452"))
		"dish_baked_potato":
			_add_m7_sphere_scaled(root, Vector3(0.0, 0.15, 0.0), 0.17, Vector3(1.25, 0.85, 0.92), Color("#B87E46"))
			_add_m7_petal_box(root, Vector3(0.0, 0.24, 0.0), Vector3(0.11, 0.06, 0.11), Color("#FCE47C"))
		"dish_pumpkin_pie", "dish_veggie_quiche":
			var fill := Color("#E68A38") if item_id == "dish_pumpkin_pie" else Color("#F2D272")
			_add_m7_cyl(root, Vector3(0.0, 0.10, 0.0), 0.23, 0.20, 0.11, Color("#E2AD64"), Vector3.ZERO, 14)
			_add_m7_cyl(root, Vector3(0.0, 0.15, 0.0), 0.20, 0.20, 0.03, fill, Vector3.ZERO, 12)
			for gx in [-0.07, 0.07]:
				_add_m7_petal_box(root, Vector3(gx, 0.175, 0.0), Vector3(0.03, 0.02, 0.34), Color("#ECA858"))
				_add_m7_petal_box(root, Vector3(0.0, 0.175, gx), Vector3(0.34, 0.02, 0.03), Color("#ECA858"))
		"dish_sugarcane_pancakes":
			for li in range(3):
				_add_m7_cyl(root, Vector3(0.0, 0.08 + float(li) * 0.065, 0.0), 0.17, 0.17, 0.055, Color("#E8AC5E"), Vector3.ZERO, 14)
			_add_m7_cyl(root, Vector3(0.0, 0.255, 0.0), 0.14, 0.14, 0.025, Color("#B4602C"), Vector3.ZERO, 12)
			_add_m7_petal_box(root, Vector3(0.0, 0.285, 0.0), Vector3(0.08, 0.045, 0.08), Color("#FCE47C"))
		"dish_fruit_tart":
			_add_m7_cyl(root, Vector3(0.0, 0.10, 0.0), 0.22, 0.19, 0.10, Color("#E2AD64"), Vector3.ZERO, 14)
			_add_m7_cyl(root, Vector3(0.0, 0.15, 0.0), 0.19, 0.19, 0.03, Color("#FAF4E2"), Vector3.ZERO, 12)
			_add_m7_sphere_scaled(root, Vector3(-0.08, 0.19, 0.04), 0.058, Vector3.ONE, Color("#D9534B"))
			_add_m7_sphere_scaled(root, Vector3(0.08, 0.19, 0.04), 0.058, Vector3.ONE, Color("#F69EA8"))
			_add_m7_sphere_scaled(root, Vector3(0.0, 0.19, -0.08), 0.058, Vector3.ONE, Color("#EE8A3A"))
		"dish_veggie_curry":
			_add_m7_sphere_scaled(root, Vector3(-0.08, 0.19, 0.0), 0.13, Vector3(0.95, 0.65, 1.15), Color("#FCF9F2"))
			_add_m7_cyl(root, Vector3(0.06, 0.175, 0.0), 0.15, 0.15, 0.03, Color("#C97E32"), Vector3.ZERO, 12)
			_add_m7_petal_box(root, Vector3(0.10, 0.205, 0.05), Vector3(0.06, 0.04, 0.06), Color("#EE8438"))
		"dish_seafood_ajillo":
			_add_m7_cyl(root, Vector3(0.0, 0.17, 0.0), 0.21, 0.21, 0.03, Color("#D8A648"), Vector3.ZERO, 12)
			_add_m7_sphere_scaled(root, Vector3(-0.07, 0.20, 0.04), 0.07, Vector3(1.1, 0.55, 0.8), Color("#8AB4C2"))
			_add_m7_sphere_scaled(root, Vector3(0.08, 0.20, -0.04), 0.07, Vector3(1.1, 0.55, 0.8), Color("#8AB4C2"))
			_add_m7_sphere_scaled(root, Vector3(0.02, 0.21, 0.08), 0.055, Vector3.ONE, Color("#DF5248"))
		"dish_pine_mushroom_potage":
			_add_m7_cyl(root, Vector3(0.0, 0.175, 0.0), 0.22, 0.22, 0.03, Color("#E4CDA0"), Vector3.ZERO, 12)
			_add_m7_petal_box(root, Vector3(-0.04, 0.20, 0.02), Vector3(0.11, 0.04, 0.08), Color("#8B5A3C"))
			_add_m7_petal_box(root, Vector3(0.06, 0.20, -0.03), Vector3(0.06, 0.02, 0.06), Color("#58A452"))
		"dish_wild_berry_tart":
			_add_m7_cyl(root, Vector3(0.0, 0.10, 0.0), 0.22, 0.19, 0.10, Color("#DCA55C"), Vector3.ZERO, 14)
			_add_m7_cyl(root, Vector3(0.0, 0.15, 0.0), 0.19, 0.19, 0.03, Color("#FAF2DF"), Vector3.ZERO, 12)
			for bp in [Vector3(-0.07, 0.19, 0.05), Vector3(0.07, 0.19, 0.04), Vector3(0.0, 0.19, -0.07), Vector3(0.0, 0.21, 0.0)]:
				_add_m7_sphere_scaled(root, bp, 0.052, Vector3.ONE, Color("#9C446C"))
		"dish_grilled_lake_trout":
			_add_m7_sphere_scaled(root, Vector3(0.0, 0.13, 0.0), 0.14, Vector3(1.65, 0.58, 0.72), Color("#B86E3E"))
			_add_m7_petal_box(root, Vector3(0.15, 0.13, 0.04), Vector3(0.09, 0.04, 0.09), Color("#F0B84C"))
			_add_m7_petal_box(root, Vector3(-0.12, 0.16, -0.06), Vector3(0.08, 0.03, 0.05), Color("#58A452"))
		"dish_pan_seared_fillet":
			_add_m7_petal_box(root, Vector3(-0.04, 0.095, 0.02), Vector3(0.26, 0.055, 0.13), Color("#D88E56"), Vector3(0.0, 14.0, 0.0))
			_add_m7_petal_box(root, Vector3(0.06, 0.115, -0.04), Vector3(0.20, 0.048, 0.11), Color("#E6A872"), Vector3(0.0, -10.0, 0.0))
			_add_m7_cyl(root, Vector3(0.14, 0.095, 0.08), 0.055, 0.055, 0.018, Color("#F6D458"), Vector3(12.0, 0.0, 16.0), 10)
			_add_m7_petal_box(root, Vector3(-0.12, 0.13, -0.02), Vector3(0.07, 0.025, 0.05), Color("#58A452"))
		"dish_seafood_chowder":
			_add_m7_cyl(root, Vector3(0.0, 0.175, 0.0), 0.22, 0.22, 0.03, Color("#F4E9D2"), Vector3.ZERO, 12)
			_add_m7_sphere_scaled(root, Vector3(-0.06, 0.20, 0.03), 0.055, Vector3(1.15, 0.6, 0.85), Color("#EB8872"))
			_add_m7_sphere_scaled(root, Vector3(0.07, 0.20, -0.02), 0.048, Vector3(1.0, 0.65, 1.0), Color("#FAF4E6"))
			_add_m7_petal_box(root, Vector3(0.0, 0.205, -0.06), Vector3(0.06, 0.02, 0.05), Color("#58A452"))
		_:
			# dish_coconut_cookies & dish_coffee_shortbread
			var ck_c := Color("#E8C48C") if item_id == "dish_coconut_cookies" else Color("#C48A54")
			for ci in range(4):
				var ca := float(ci) * TAU / 4.0
				_add_m7_cyl(root, Vector3(cos(ca) * 0.09, 0.09 + float(ci % 2) * 0.04, sin(ca) * 0.09), 0.085, 0.085, 0.04, ck_c, Vector3.ZERO, 10)
	if HOT_STEAM_DISH_IDS.has(item_id):
		_attach_coffee_steam_quads(root, Vector3(0.0, 0.34, 0.0), 0.88)


static func _build_gyroid_fragment(root: Node3D) -> void:
	_add_m7_sphere_scaled(root, Vector3(0.0, 0.16, 0.0), 0.18, Vector3(1.15, 0.85, 0.75), Color("#C88A66"), Vector3(14, 18, 0))
	_add_m7_petal_box(root, Vector3(-0.05, 0.18, 0.12), Vector3(0.045, 0.045, 0.04), Color("#332425"))
	_add_m7_petal_box(root, Vector3(0.06, 0.17, 0.12), Vector3(0.045, 0.045, 0.04), Color("#332425"))


static func _build_gyroid_sculpture(root: Node3D, item_id: String, variant_override: String = "") -> void:
	## Carbon §2.3: 9 musical gyroids with standard 4-pivot rig (`BodyPivot`, `HeadCrownPivot`, `LeftArmPivot`, `RightArmPivot`) & #332425 face!
	var main_c := Color("#DFB48C")
	var hi_c := Color("#FAF0DC")
	var crown_c := Color("#EAC465")
	match item_id:
		"gyroid_bubbloid": main_c = Color("#7EB8D4"); hi_c = Color("#CBE8F6"); crown_c = Color("#FAF6EE")
		"gyroid_woodtok": main_c = Color("#689862"); hi_c = Color("#98C882"); crown_c = Color("#F29AB0")
		"gyroid_marimba": main_c = Color("#E6BE5A"); hi_c = Color("#FCE494"); crown_c = Color("#C87454")
		"gyroid_shaker": main_c = Color("#E6BE5A"); hi_c = Color("#FCE494"); crown_c = Color("#6EAE5A")
		"gyroid_bassboom": main_c = Color("#C87454"); hi_c = Color("#E6A27C"); crown_c = Color("#F6EFE0")
		"gyroid_ocarina": main_c = Color("#8EB89A"); hi_c = Color("#C4E0C8"); crown_c = Color("#5B886C")
		"gyroid_chimebell": main_c = Color("#DFB48C"); hi_c = Color("#FAF0DC"); crown_c = Color("#EAC465")
		"gyroid_springboing": main_c = Color("#C89EB8"); hi_c = Color("#EED8E6"); crown_c = Color("#FFF0B8")
		"gyroid_beidou": main_c = Color("#78503C"); hi_c = Color("#38645E"); crown_c = Color("#EAC465")
	if not variant_override.is_empty():
		match variant_override.to_lower():
			"mint", "sage", "celadon": main_c = Color("#88B89A")
			"cream", "ivory", "pearl": main_c = Color("#EAE0CC")
			"sky", "cobalt", "teal": main_c = Color("#6CA2C8")
			"coral", "berry", "rose": main_c = Color("#D87872")
			"walnut", "bronze", "rust": main_c = Color("#8C5840")

	_add_m7_cyl(root, Vector3(0.0, 0.02, 0.0), 0.18, 0.19, 0.04, Color("#9E7458"), Vector3.ZERO, 12)
	var body := Node3D.new()
	body.name = "BodyPivot"
	body.position = Vector3(0.0, 0.04, 0.0)
	root.add_child(body)

	var body_r := 0.165 if item_id == "gyroid_bassboom" else 0.135
	_add_m7_cyl(body, Vector3(0.0, 0.22, 0.0), body_r * 0.92, body_r, 0.44, main_c, Vector3.ZERO, 12)
	_add_m7_sphere_scaled(body, Vector3(0.0, 0.44, 0.0), body_r * 0.94, Vector3(1.0, 0.72, 1.0), hi_c)
	# Warm plum-charcoal eyes & blowing mouth (#332425 — ZERO pure black!)
	_add_m7_cyl(body, Vector3(-0.052, 0.34, body_r * 0.88), 0.025, 0.025, 0.04, Color("#332425"), Vector3(90, 0, 0), 8)
	_add_m7_cyl(body, Vector3(0.052, 0.34, body_r * 0.88), 0.025, 0.025, 0.04, Color("#332425"), Vector3(90, 0, 0), 8)
	_add_m7_cyl(body, Vector3(0.0, 0.25, body_r * 0.90), 0.032, 0.032, 0.05, Color("#332425"), Vector3(90, 0, 0), 8)

	var crown := Node3D.new()
	crown.name = "HeadCrownPivot"
	crown.position = Vector3(0.0, 0.48, 0.0)
	body.add_child(crown)
	if item_id == "gyroid_beidou":
		# Barista Beidou coffee-bean beret + round brass glasses + pine apron!
		_add_m7_sphere_scaled(crown, Vector3(0.0, 0.05, 0.0), 0.14, Vector3(1.15, 0.55, 1.10), Color("#6E4432"))
		_add_m7_petal_box(body, Vector3(0.0, 0.16, body_r * 0.86), Vector3(0.18, 0.22, 0.04), Color("#38645E"))
		_add_m7_cyl(body, Vector3(-0.052, 0.34, body_r * 0.96), 0.042, 0.042, 0.016, crown_c, Vector3(90, 0, 0), 10, 0.4)
		_add_m7_cyl(body, Vector3(0.052, 0.34, body_r * 0.96), 0.042, 0.042, 0.016, crown_c, Vector3(90, 0, 0), 10, 0.4)
	elif item_id == "gyroid_bubbloid":
		_add_m7_sphere_scaled(crown, Vector3(-0.04, 0.08, 0.0), 0.075, Vector3.ONE, crown_c)
		_add_m7_sphere_scaled(crown, Vector3(0.06, 0.13, 0.0), 0.052, Vector3.ONE, hi_c)
	elif item_id == "gyroid_chimebell":
		_add_m7_cyl(crown, Vector3(0.0, 0.08, 0.0), 0.04, 0.13, 0.16, crown_c, Vector3.ZERO, 10, 0.4)
	elif item_id == "gyroid_ocarina":
		_add_m7_cyl(crown, Vector3(0.0, 0.09, 0.0), 0.06, 0.075, 0.18, crown_c, Vector3(0, 0, 14), 10)
	else:
		_add_m7_cyl(crown, Vector3(0.0, 0.06, 0.0), 0.11, 0.12, 0.10, crown_c, Vector3.ZERO, 10)

	for side_i in [-1, 1]:
		var arm := Node3D.new()
		arm.name = "LeftArmPivot" if side_i < 0 else "RightArmPivot"
		arm.position = Vector3(float(side_i) * (body_r + 0.03), 0.28, 0.02)
		body.add_child(arm)
		_add_m7_cyl(arm, Vector3(float(side_i) * 0.05, 0.0, 0.0), 0.035, 0.04, 0.14, main_c, Vector3(0, 0, float(side_i) * 52.0))


static func _attach_coffee_steam_quads(parent: Node3D, pos: Vector3, sc: float = 1.0) -> void:
	var sh := load("res://shaders/coffee_steam.gdshader") as Shader
	if sh == null:
		return
	var mat := ShaderMaterial.new()
	mat.shader = sh
	var qm := QuadMesh.new()
	qm.size = Vector2(0.24 * sc, 0.40 * sc)
	for i in range(2):
		var mi := MeshInstance3D.new()
		mi.mesh = qm
		mi.position = pos
		mi.rotation_degrees.y = 45.0 if i == 0 else -45.0
		mi.material_override = mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		parent.add_child(mi)


static func _build_cafe_item_or_prop(root: Node3D, item_id: String, catalog: ValleyCatalog = null) -> void:
	## Carbon §3.2 & §3.5: Cafe brews, takeout cup, 4 patron reward furniture, and 6 interior bar sculptures!
	match item_id:
		"cafe_takeout_coffee", "cafe_takeout_tide":
			# Classic hot espresso takeout cup w/ deep ocean-cobalt thermal sleeve & dark sipper lid
			_add_m7_cyl(root, Vector3(0.0, 0.18, 0.0), 0.122, 0.088, 0.32, Color("#FAF4E6"), Vector3.ZERO, 14)
			_add_m7_cyl(root, Vector3(0.0, 0.18, 0.0), 0.114, 0.102, 0.13, Color("#4A7498"), Vector3.ZERO, 14)
			_add_m7_cyl(root, Vector3(0.0, 0.35, 0.0), 0.132, 0.128, 0.045, Color("#4A342C"), Vector3.ZERO, 14)
			_add_m7_petal_box(root, Vector3(0.045, 0.376, 0.04), Vector3(0.036, 0.018, 0.024), Color("#EAC465"))
		"cafe_takeout_oat":
			# Tall iced sea-salt oat latte clear dome cup w/ 3-layer gradient & paper straw
			_add_m7_cyl(root, Vector3(0.0, 0.08, 0.0), 0.098, 0.088, 0.12, Color("#7A4E34"), Vector3.ZERO, 14)
			_add_m7_cyl(root, Vector3(0.0, 0.19, 0.0), 0.114, 0.098, 0.13, Color("#E8D6BC"), Vector3.ZERO, 14)
			_add_m7_cyl(root, Vector3(0.0, 0.285, 0.0), 0.124, 0.114, 0.065, Color("#FFF9EE"), Vector3.ZERO, 14)
			_add_m7_sphere_scaled(root, Vector3(0.0, 0.32, 0.0), 0.122, Vector3(1.0, 0.72, 1.0), Color("#E4F2F6"))
			_add_m7_cyl(root, Vector3(0.035, 0.39, -0.02), 0.014, 0.014, 0.24, Color("#D99B58"), Vector3(10, 0, -14), 8)
		"cafe_takeout_citrus":
			# Iced honey-citrus cold brew tumbler w/ orange wheel garnish & mint straw
			_add_m7_cyl(root, Vector3(0.0, 0.16, 0.0), 0.118, 0.092, 0.28, Color("#E89638"), Vector3.ZERO, 14)
			_add_m7_cyl(root, Vector3(0.0, 0.16, 0.0), 0.122, 0.108, 0.09, Color("#FFF6DF"), Vector3.ZERO, 14)
			_add_m7_cyl(root, Vector3(0.0, 0.315, 0.0), 0.128, 0.124, 0.032, Color("#FAF4E6"), Vector3.ZERO, 14)
			_add_m7_cyl(root, Vector3(-0.075, 0.34, 0.045), 0.058, 0.058, 0.02, Color("#F49E32"), Vector3(22, 0, -28), 10)
			_add_m7_cyl(root, Vector3(0.04, 0.38, -0.02), 0.014, 0.014, 0.22, Color("#6EB87E"), Vector3(8, 0, -12), 8)
		"cafe_takeout_mocha":
			# Terracotta-sleeved mocha cup topped w/ tall whipped cream swirl & cinnamon stick
			_add_m7_cyl(root, Vector3(0.0, 0.16, 0.0), 0.12, 0.088, 0.28, Color("#FAF2E4"), Vector3.ZERO, 14)
			_add_m7_cyl(root, Vector3(0.0, 0.16, 0.0), 0.115, 0.102, 0.12, Color("#C46D52"), Vector3.ZERO, 14)
			_add_m7_sphere_scaled(root, Vector3(0.0, 0.32, 0.0), 0.112, Vector3(1.02, 0.78, 1.02), Color("#FFF9EE"))
			_add_m7_sphere_scaled(root, Vector3(0.0, 0.39, 0.0), 0.068, Vector3(0.95, 0.85, 0.95), Color("#FFFDF6"))
			_add_m7_cyl(root, Vector3(0.055, 0.40, 0.02), 0.015, 0.015, 0.16, Color("#7A452E"), Vector3(16, 0, -24), 8)
		"cafe_blend_tide":
			# 1. 潮音深烘拼配: Deep ocean-cobalt porcelain espresso cup on wide saucer + brass spoon
			_add_m7_cyl(root, Vector3(0.0, 0.024, 0.0), 0.24, 0.17, 0.036, Color("#EBF2F7"), Vector3.ZERO, 16)
			_add_m7_cyl(root, Vector3(0.0, 0.044, 0.0), 0.242, 0.236, 0.010, Color("#467498"), Vector3.ZERO, 16)
			_add_m7_cyl(root, Vector3(0.0, 0.128, 0.0), 0.132, 0.092, 0.165, Color("#3E698C"), Vector3.ZERO, 14)
			_add_m7_cyl(root, Vector3(0.0, 0.202, 0.0), 0.118, 0.118, 0.020, Color("#3D2420"), Vector3.ZERO, 14)
			_add_m7_cyl(root, Vector3(0.0, 0.213, 0.0), 0.134, 0.134, 0.013, Color("#EAC465"), Vector3.ZERO, 14, 0.42)
			_add_m7_petal_box(root, Vector3(0.145, 0.132, 0.0), Vector3(0.068, 0.096, 0.028), Color("#EAC465"))
			_add_m7_petal_box(root, Vector3(0.03, 0.052, 0.145), Vector3(0.19, 0.014, 0.028), Color("#EAC465"))
			_attach_coffee_steam_quads(root, Vector3(0.0, 0.38, 0.0), 0.90)
		"cafe_oat_latte":
			# 2. 海盐燕麦拿铁: Tall layered cafe latte glass tumbler on round cork coaster + biscuit stick
			_add_m7_cyl(root, Vector3(0.0, 0.018, 0.0), 0.148, 0.145, 0.028, Color("#B88456"), Vector3.ZERO, 14)
			_add_m7_cyl(root, Vector3(0.0, 0.082, 0.0), 0.104, 0.094, 0.105, Color("#6E4430"), Vector3.ZERO, 14)
			_add_m7_cyl(root, Vector3(0.0, 0.192, 0.0), 0.118, 0.104, 0.125, Color("#E6D2B5"), Vector3.ZERO, 14)
			_add_m7_cyl(root, Vector3(0.0, 0.282, 0.0), 0.126, 0.118, 0.062, Color("#FAF5EA"), Vector3.ZERO, 14)
			_add_m7_sphere_scaled(root, Vector3(0.0, 0.318, 0.0), 0.116, Vector3(1.0, 0.42, 1.0), Color("#FFFDF6"))
			_add_m7_petal_box(root, Vector3(0.0, 0.348, 0.0), Vector3(0.14, 0.012, 0.024), Color("#D48C46"))
			_add_m7_cyl(root, Vector3(0.065, 0.355, -0.02), 0.016, 0.016, 0.15, Color("#D69E5C"), Vector3(14, 0, -24), 8)
		"cafe_citrus_brew":
			# 3. 蜜柑手冲: Flared honey-amber pour-over glass server on square oak trivet + bright orange wheel & mint leaf
			_add_m7_petal_box(root, Vector3(0.0, 0.020, 0.0), Vector3(0.30, 0.032, 0.30), Color("#9C6B43"))
			_add_m7_cyl(root, Vector3(0.0, 0.115, 0.0), 0.112, 0.148, 0.165, Color("#E89238"), Vector3.ZERO, 14)
			_add_m7_cyl(root, Vector3(0.0, 0.215, 0.0), 0.132, 0.106, 0.055, Color("#FCEAC8"), Vector3.ZERO, 14)
			_add_m7_petal_box(root, Vector3(0.145, 0.135, 0.0), Vector3(0.062, 0.115, 0.026), Color("#5E3E2C"))
			_add_m7_cyl(root, Vector3(-0.095, 0.255, 0.04), 0.072, 0.072, 0.022, Color("#F59B2E"), Vector3(18, 0, -32), 12)
			_add_m7_cyl(root, Vector3(-0.095, 0.257, 0.04), 0.052, 0.052, 0.025, Color("#FFD26A"), Vector3(18, 0, -32), 10)
			_add_m7_sphere_scaled(root, Vector3(0.04, 0.248, -0.04), 0.042, Vector3(1.3, 0.35, 0.75), Color("#5CA868"))
		"cafe_cane_mocha":
			# 4. 蔗香琥珀摩卡: Plump terracotta bistro mug w/ tall whipped-cream peak, cocoa wafer & cinnamon stick
			_add_m7_cyl(root, Vector3(0.0, 0.138, 0.0), 0.142, 0.118, 0.235, Color("#C66E52"), Vector3.ZERO, 14)
			_add_m7_cyl(root, Vector3(0.0, 0.036, 0.0), 0.124, 0.115, 0.038, Color("#8E4C38"), Vector3.ZERO, 14)
			_add_m7_petal_box(root, Vector3(0.162, 0.142, 0.0), Vector3(0.075, 0.125, 0.034), Color("#C66E52"))
			_add_m7_sphere_scaled(root, Vector3(0.0, 0.268, 0.0), 0.128, Vector3(1.02, 0.62, 1.02), Color("#FAF3E6"))
			_add_m7_sphere_scaled(root, Vector3(0.0, 0.334, 0.0), 0.082, Vector3(0.96, 0.78, 0.96), Color("#FFFDF7"))
			_add_m7_petal_box(root, Vector3(-0.048, 0.355, 0.03), Vector3(0.056, 0.064, 0.016), Color("#4A2B24"))
			_add_m7_cyl(root, Vector3(0.058, 0.358, -0.02), 0.017, 0.017, 0.16, Color("#7D472D"), Vector3(18, 0, -26), 8)
		"furn_bone_china_cup":
			var cup_c := Color("#FAF6EE")
			var rim_c := Color("#EAC465")
			var liq_c := Color("#4E2F2A")
			_add_m7_cyl(root, Vector3(0.0, 0.025, 0.0), 0.22, 0.16, 0.04, cup_c, Vector3.ZERO, 14)
			_add_m7_cyl(root, Vector3(0.0, 0.14, 0.0), 0.13, 0.10, 0.20, cup_c, Vector3.ZERO, 14)
			_add_m7_cyl(root, Vector3(0.0, 0.22, 0.0), 0.115, 0.115, 0.02, liq_c, Vector3.ZERO, 12)
			_add_m7_cyl(root, Vector3(0.0, 0.232, 0.0), 0.132, 0.132, 0.014, rim_c, Vector3.ZERO, 12, 0.4)
			_add_m7_petal_box(root, Vector3(0.14, 0.14, 0.0), Vector3(0.07, 0.11, 0.03), cup_c)
			_attach_coffee_steam_quads(root, Vector3(0.0, 0.42, 0.0), 0.95)
		"furn_coffee_beans":
			_add_m7_cyl(root, Vector3(0.0, 0.19, 0.0), 0.15, 0.15, 0.34, Color("#6A4230"), Vector3.ZERO, 12)
			_add_m7_cyl(root, Vector3(0.0, 0.37, 0.0), 0.155, 0.155, 0.05, Color("#C48A54"), Vector3.ZERO, 12)
			_add_m7_petal_box(root, Vector3(0.0, 0.19, 0.152), Vector3(0.16, 0.12, 0.02), Color("#FAF4E6"))
		"furn_coffee_plant":
			IslePlant3DScript.build_botanical_furniture(root, "furn_coffee_plant", catalog)
		"furn_siphon_brewer", "furn_cafe_siphon_rig":
			_add_m7_petal_box(root, Vector3(0.0, 0.04, 0.0), Vector3(0.46, 0.08, 0.26), Color("#5A3B2C"))
			for sx in [-0.14, 0.14]:
				_add_m7_cyl(root, Vector3(sx, 0.28, -0.06), 0.022, 0.022, 0.44, Color("#EAC465"), Vector3.ZERO, 8, 0.42)
				_add_m7_sphere_scaled(root, Vector3(sx, 0.18, 0.02), 0.095, Vector3.ONE, Color("#5A322A"))
				_add_m7_sphere_scaled(root, Vector3(sx, 0.39, 0.02), 0.088, Vector3.ONE, Color("#CBE8F6"))
				_add_m7_sphere_scaled(root, Vector3(sx, 0.09, 0.02), 0.032, Vector3.ONE, Color("#FFAD4E"), Vector3.ZERO, Color("#FFAD4E"), 0.55)
		"furn_cafe_curved_counter":
			_add_m7_petal_box(root, Vector3(0.0, 0.50, 0.0), Vector3(4.6, 0.98, 0.88), Color("#6E4834"))
			_add_m7_petal_box(root, Vector3(0.0, 1.02, 0.03), Vector3(4.76, 0.09, 1.02), Color("#4E3226"))
			_add_m7_petal_box(root, Vector3(-2.15, 0.50, -0.58), Vector3(0.88, 0.98, 1.25), Color("#6E4834"))
			_add_m7_petal_box(root, Vector3(-2.15, 1.02, -0.58), Vector3(1.02, 0.09, 1.35), Color("#4E3226"))
			_add_m7_cyl(root, Vector3(0.0, 0.16, 0.50), 0.028, 0.028, 4.4, Color("#EAC465"), Vector3(0, 0, 90), 8, 0.42)
			for si in range(14):
				var sx := -2.0 + float(si) * 0.30
				_add_m7_petal_box(root, Vector3(sx, 0.52, 0.45), Vector3(0.08, 0.86, 0.04), Color("#946244"))
			# Freshly brewed steaming cup waiting on center counter!
			var cup_n := Node3D.new()
			cup_n.position = Vector3(0.12, 1.06, 0.10)
			_build_cafe_item_or_prop(cup_n, "cafe_blend_tide", catalog)
			root.add_child(cup_n)
		"furn_cafe_vintage_grinder":
			_add_m7_petal_box(root, Vector3(0.0, 0.14, 0.0), Vector3(0.24, 0.26, 0.24), Color("#A64446"))
			_add_m7_sphere_scaled(root, Vector3(0.0, 0.31, 0.0), 0.11, Vector3(1.0, 0.75, 1.0), Color("#EAC465"), Vector3.ZERO, Color(0, 0, 0, 0), 0.0, 0.42)
			_add_m7_cyl(root, Vector3(0.14, 0.16, 0.0), 0.14, 0.14, 0.03, Color("#3A3538"), Vector3(0, 0, 90), 12)
		"furn_cafe_barstool":
			_add_m7_cyl(root, Vector3(0.0, 0.68, 0.0), 0.21, 0.21, 0.09, Color("#38645E"), Vector3.ZERO, 12)
			_add_m7_cyl(root, Vector3(0.0, 0.24, 0.0), 0.17, 0.17, 0.03, Color("#EAC465"), Vector3.ZERO, 12, 0.42)
			for lx in [-0.14, 0.14]:
				for lz in [-0.14, 0.14]:
					_add_m7_cyl(root, Vector3(lx, 0.34, lz), 0.026, 0.032, 0.66, Color("#4E3226"))
		"furn_cafe_back_shelf":
			_add_m7_petal_box(root, Vector3(0.0, 1.18, 0.0), Vector3(3.10, 2.30, 0.36), Color("#4E3226"))
			var mug_cols := [Color("#F08A5D"), Color("#8FD6A0"), Color("#F8D466"), Color("#7EB8D4")]
			for row_i in range(3):
				var sy := 0.56 + float(row_i) * 0.62
				_add_m7_petal_box(root, Vector3(0.0, sy, 0.04), Vector3(2.90, 0.06, 0.34), Color("#78503C"))
				for mi in range(5):
					var mx := -1.10 + float(mi) * 0.55
					_add_m7_cyl(root, Vector3(mx, sy + 0.13, 0.06), 0.09, 0.08, 0.18, mug_cols[(mi + row_i) % mug_cols.size()])
		"furn_cafe_pendant_trio":
			for px in [-1.52, 1.52]:
				_add_m7_cyl(root, Vector3(px, 3.65, -0.18), 0.018, 0.018, 0.9, Color("#EAC465"), Vector3.ZERO, 8, 0.42)
				_add_m7_cyl(root, Vector3(px, 3.22, -0.18), 0.08, 0.24, 0.18, Color("#FFCA68"), Vector3.ZERO, 12)
				var pl := OmniLight3D.new()
				pl.position = Vector3(px, 2.95, -0.10)
				pl.light_color = Color("#FFB454"); pl.light_energy = 0.52; pl.omni_range = 4.2; pl.omni_attenuation = 1.7
				root.add_child(pl)


static func _try_build_m8_seasonal_item(root: Node3D, item_id: String, idef: Dictionary, catalog: ValleyCatalog = null) -> bool:
	## Procedural 3D sculpted models for all M8 Seasonal Festival items (zero pure black, warm pixel palette!).
	var col_hex := String(idef.get("color", "#E5816E"))
	var main_c := Color(col_hex) if Color.html_is_valid(col_hex) else Color("#E5816E")
	if item_id == "cherry_blossom_petal":
		_add_m7_petal_box(root, Vector3(0.0, 0.06, 0.0), Vector3(0.28, 0.04, 0.20), Color("#F9BFD0"), Vector3(0.0, 18.0, 0.0))
		_add_m7_petal_box(root, Vector3(0.06, 0.09, -0.04), Vector3(0.18, 0.04, 0.14), Color("#FCE4EC"), Vector3(0.0, -24.0, 0.0))
		return true
	if item_id in ["item_candy", "item_lollipop"]:
		if item_id == "item_lollipop":
			_add_m7_cyl(root, Vector3(0.0, 0.14, 0.0), 0.025, 0.025, 0.28, Color("#FAF4E6"))
			_add_m7_cyl(root, Vector3(0.0, 0.34, 0.0), 0.14, 0.14, 0.07, Color("#F2C44E"), Vector3(90.0, 0.0, 0.0))
			_add_m7_cyl(root, Vector3(0.0, 0.34, 0.0), 0.08, 0.08, 0.08, Color("#F08A5D"), Vector3(90.0, 0.0, 0.0))
		else:
			_add_m7_petal_box(root, Vector3(0.0, 0.11, 0.0), Vector3(0.24, 0.16, 0.16), Color("#F08A5D"))
			_add_m7_petal_box(root, Vector3(-0.17, 0.11, 0.0), Vector3(0.10, 0.12, 0.08), Color("#F8D466"))
			_add_m7_petal_box(root, Vector3(0.17, 0.11, 0.0), Vector3(0.10, 0.12, 0.08), Color("#F8D466"))
		return true
	if item_id == "item_magic_gift_sack":
		_add_m7_cyl(root, Vector3(0.0, 0.22, 0.0), 0.20, 0.26, 0.42, Color("#D85858"))
		_add_m7_cyl(root, Vector3(0.0, 0.42, 0.0), 0.14, 0.14, 0.06, Color("#F8D466"))
		_add_m7_petal_box(root, Vector3(0.0, 0.50, 0.0), Vector3(0.26, 0.12, 0.22), Color("#FAF4E6"))
		return true
	if item_id in ["item_glow_lightstick", "toy_red_sparkler", "toy_blue_sparkler", "toy_fountain_firework", "toy_bubble_blower", "toy_pinwheel", "toy_uchiwa_fan"]:
		if item_id == "toy_fountain_firework":
			# Striped cylindrical firework mortar fountain + golden fuse spark
			_add_m7_cyl(root, Vector3(0.0, 0.14, 0.0), 0.14, 0.17, 0.28, Color("#E55A4E"))
			_add_m7_cyl(root, Vector3(0.0, 0.14, 0.0), 0.16, 0.16, 0.08, Color("#F8D466"))
			_add_m7_cyl(root, Vector3(0.0, 0.34, 0.0), 0.04, 0.12, 0.14, Color("#FAF4E6"))
			_add_m7_petal_box(root, Vector3(0.0, 0.46, 0.0), Vector3(0.10, 0.10, 0.10), Color("#FFD24C"), Vector3(0.0, 45.0, 0.0))
			return true
		if item_id == "toy_bubble_blower":
			# Aqua bubble bottle + circular gold bubble-wand ring on top!
			_add_m7_cyl(root, Vector3(0.0, 0.13, 0.0), 0.11, 0.12, 0.24, Color("#7ECFE8"))
			_add_m7_cyl(root, Vector3(0.0, 0.27, 0.0), 0.06, 0.06, 0.06, Color("#F8D466"))
			_add_m7_cyl(root, Vector3(0.0, 0.35, 0.0), 0.02, 0.02, 0.12, Color("#FAF4E6"))
			# Bubble wand hollow ring made of 4 crisp segments around a clear hole
			_add_m7_petal_box(root, Vector3(0.0, 0.50, 0.0), Vector3(0.16, 0.035, 0.035), Color("#F08A5D"))
			_add_m7_petal_box(root, Vector3(0.0, 0.38, 0.0), Vector3(0.16, 0.035, 0.035), Color("#F08A5D"))
			_add_m7_petal_box(root, Vector3(-0.075, 0.44, 0.0), Vector3(0.035, 0.14, 0.035), Color("#F08A5D"))
			_add_m7_petal_box(root, Vector3(0.075, 0.44, 0.0), Vector3(0.035, 0.14, 0.035), Color("#F08A5D"))
			return true
		_add_m7_cyl(root, Vector3(0.0, 0.16, 0.0), 0.035, 0.035, 0.30, Color("#5E4438"))
		if item_id == "toy_pinwheel":
			_add_m7_petal_box(root, Vector3(0.0, 0.36, 0.04), Vector3(0.32, 0.09, 0.04), Color("#F08A5D"), Vector3(0.0, 0.0, 35.0))
			_add_m7_petal_box(root, Vector3(0.0, 0.36, 0.04), Vector3(0.09, 0.32, 0.04), Color("#8FD6A0"), Vector3(0.0, 0.0, 35.0))
		elif item_id == "toy_uchiwa_fan":
			_add_m7_cyl(root, Vector3(0.0, 0.36, 0.0), 0.19, 0.19, 0.04, Color("#8FD6A0"), Vector3(90.0, 0.0, 0.0))
			_add_m7_cyl(root, Vector3(0.0, 0.36, 0.01), 0.11, 0.11, 0.05, Color("#FAF4E6"), Vector3(90.0, 0.0, 0.0))
		elif item_id == "item_glow_lightstick":
			# Sleek glowing concert/NYE neon baton with distinct guard ring & emissive glow!
			_add_m7_cyl(root, Vector3(0.0, 0.28, 0.0), 0.065, 0.065, 0.04, Color("#F8D466"), Vector3.ZERO, 10, 0.45)
			_add_m7_cyl(root, Vector3(0.0, 0.44, 0.0), 0.055, 0.055, 0.28, Color("#8FD6A0"), Vector3.ZERO, 10, 0.0, Color("#98F0B4"), 0.88)
			_add_m7_cyl(root, Vector3(0.0, 0.59, 0.0), 0.050, 0.030, 0.05, Color("#FAF4E6"), Vector3.ZERO, 10, 0.0, Color("#F8F4D8"), 0.55)
		else:
			# Handheld sparkler wand with glowing star burst tip
			_add_m7_cyl(root, Vector3(0.0, 0.34, 0.0), 0.022, 0.022, 0.22, Color("#A8A39A"))
			_add_m7_petal_box(root, Vector3(0.0, 0.48, 0.0), Vector3(0.24, 0.06, 0.06), main_c, Vector3(0.0, 0.0, 25.0))
			_add_m7_petal_box(root, Vector3(0.0, 0.48, 0.0), Vector3(0.06, 0.24, 0.06), Color("#FFE278"), Vector3(0.0, 0.0, 25.0))
		return true
	if item_id == "item_sparkling_cider":
		_add_m7_cyl(root, Vector3(0.0, 0.04, 0.0), 0.10, 0.10, 0.04, Color("#DFB553"))
		_add_m7_cyl(root, Vector3(0.0, 0.14, 0.0), 0.03, 0.03, 0.18, Color("#DFB553"))
		_add_m7_cyl(root, Vector3(0.0, 0.30, 0.0), 0.11, 0.08, 0.22, Color("#F8D466"))
		return true
	if item_id.begins_with("trophy_fish_") or item_id.begins_with("trophy_bug_"):
		var is_gold := item_id.ends_with("_gold")
		var is_silver := item_id.ends_with("_silver")
		var metal_c := Color("#F4C448") if is_gold else (Color("#DCE2EC") if is_silver else Color("#C87E4A"))
		var metal_hi := Color("#FFE082") if is_gold else (Color("#F2F6FA") if is_silver else Color("#E29D66"))
		var metal_sh := Color("#BE8B28") if is_gold else (Color("#9AA4B4") if is_silver else Color("#8E542E"))
		# Two-tier dark walnut wood plinth + engraved metallic front plaque
		_add_m7_petal_box(root, Vector3(0.0, 0.055, 0.0), Vector3(0.38, 0.11, 0.34), Color("#583C2E"))
		_add_m7_petal_box(root, Vector3(0.0, 0.135, 0.0), Vector3(0.30, 0.06, 0.26), Color("#724E3A"))
		_add_m7_petal_box(root, Vector3(0.0, 0.065, 0.175), Vector3(0.20, 0.055, 0.02), metal_hi, Vector3.ZERO, Color(0, 0, 0, 0), 0.0, 0.55)
		# Flared trophy stem & collar
		_add_m7_cyl(root, Vector3(0.0, 0.19, 0.0), 0.055, 0.105, 0.06, metal_sh, Vector3.ZERO, 12, 0.55)
		_add_m7_cyl(root, Vector3(0.0, 0.27, 0.0), 0.048, 0.052, 0.12, metal_c, Vector3.ZERO, 12, 0.55)
		# Classic metallic trophy goblet bowl + hollow dark rim interior
		_add_m7_cyl(root, Vector3(0.0, 0.43, 0.0), 0.175, 0.095, 0.24, metal_c, Vector3.ZERO, 14, 0.58)
		_add_m7_cyl(root, Vector3(0.0, 0.55, 0.0), 0.188, 0.182, 0.032, metal_hi, Vector3.ZERO, 14, 0.62)
		_add_m7_cyl(root, Vector3(0.0, 0.555, 0.0), 0.135, 0.135, 0.026, metal_sh, Vector3.ZERO, 12, 0.40)
		# Twin classic curved trophy handles on -X and +X
		for hs in [-1.0, 1.0]:
			_add_m7_petal_box(root, Vector3(hs * 0.21, 0.49, 0.0), Vector3(0.09, 0.035, 0.035), metal_hi, Vector3.ZERO, Color(0, 0, 0, 0), 0.0, 0.58)
			_add_m7_petal_box(root, Vector3(hs * 0.245, 0.42, 0.0), Vector3(0.035, 0.15, 0.035), metal_c, Vector3.ZERO, Color(0, 0, 0, 0), 0.0, 0.58)
			_add_m7_petal_box(root, Vector3(hs * 0.19, 0.35, 0.0), Vector3(0.10, 0.035, 0.035), metal_sh, Vector3.ZERO, Color(0, 0, 0, 0), 0.0, 0.55)
		# Crowning metallic emblem: leaping fish crest for Fishing Tourney, winged crest for Bug-Off
		if item_id.begins_with("trophy_fish_"):
			_add_m7_sphere_scaled(root, Vector3(0.02, 0.65, 0.0), 0.085, Vector3(1.55, 0.72, 0.45), metal_hi, Vector3(0.0, 0.0, 18.0), Color(0, 0, 0, 0), 0.0, 0.62)
			_add_m7_petal_box(root, Vector3(-0.12, 0.61, 0.0), Vector3(0.09, 0.12, 0.035), metal_c, Vector3(0.0, 0.0, -20.0), Color(0, 0, 0, 0), 0.0, 0.58)
			_add_m7_petal_box(root, Vector3(0.02, 0.71, 0.0), Vector3(0.08, 0.045, 0.03), metal_c, Vector3(0.0, 0.0, 14.0), Color(0, 0, 0, 0), 0.0, 0.58)
		else:
			_add_m7_sphere_scaled(root, Vector3(0.0, 0.64, 0.0), 0.065, Vector3(0.70, 1.25, 0.60), metal_c, Vector3.ZERO, Color(0, 0, 0, 0), 0.0, 0.60)
			for ws in [-1.0, 1.0]:
				_add_m7_sphere_scaled(root, Vector3(ws * 0.095, 0.67, 0.0), 0.068, Vector3(1.25, 0.85, 0.35), metal_hi, Vector3(0.0, 0.0, ws * 22.0), Color(0, 0, 0, 0), 0.0, 0.62)
		return true
	if item_id == "item_red_envelope":
		# Sculpted crimson silk Spring Festival red packet w/ embossed gold medallion & triangular gold flap!
		_add_m7_petal_box(root, Vector3(0.0, 0.24, 0.0), Vector3(0.30, 0.42, 0.05), Color("#D9473E"))
		_add_m7_petal_box(root, Vector3(0.0, 0.36, 0.03), Vector3(0.28, 0.14, 0.02), Color("#C23A32"))
		_add_m7_petal_box(root, Vector3(0.0, 0.28, 0.045), Vector3(0.11, 0.11, 0.025), Color("#F8D466"), Vector3(0.0, 0.0, 45.0))
		_add_m7_petal_box(root, Vector3(0.0, 0.06, 0.035), Vector3(0.24, 0.03, 0.02), Color("#F2C44E"))
		return true
	if item_id == "item_spring_lantern_hand":
		# Wooden carrying handle + hanging emissive crimson palace lantern + gold endcaps & golden tassel!
		_add_m7_cyl(root, Vector3(-0.14, 0.34, 0.0), 0.022, 0.022, 0.48, Color("#7A5236"), Vector3(0.0, 0.0, -35.0))
		_add_m7_cyl(root, Vector3(0.08, 0.32, 0.0), 0.14, 0.14, 0.22, Color("#E54D42"), Vector3.ZERO, 12, 0.0, Color("#FF7448"), 0.85)
		_add_m7_cyl(root, Vector3(0.08, 0.44, 0.0), 0.09, 0.09, 0.04, Color("#F8D466"), Vector3.ZERO, 10, 0.55)
		_add_m7_cyl(root, Vector3(0.08, 0.20, 0.0), 0.09, 0.09, 0.04, Color("#F8D466"), Vector3.ZERO, 10, 0.55)
		_add_m7_cyl(root, Vector3(0.08, 0.10, 0.0), 0.025, 0.045, 0.14, Color("#F2C44E"))
		return true
	if item_id == "furn_spring_kumquat_tree":
		# Lucky New Year kumquat bonsai in crimson glazed pot dotted with bright golden kumquats!
		_add_m7_cyl(root, Vector3(0.0, 0.14, 0.0), 0.24, 0.17, 0.26, Color("#C9423B"), Vector3.ZERO, 14)
		_add_m7_cyl(root, Vector3(0.0, 0.265, 0.0), 0.26, 0.26, 0.042, Color("#F4C852"), Vector3.ZERO, 14, 0.48)
		_add_m7_cyl(root, Vector3(0.0, 0.42, 0.0), 0.06, 0.085, 0.30, Color("#7A5438"), Vector3.ZERO, 10)
		_add_m7_sphere_scaled(root, Vector3(0.0, 0.66, 0.0), 0.34, Vector3(1.08, 0.92, 1.08), Color("#46824C"))
		_add_m7_sphere_scaled(root, Vector3(0.0, 0.86, 0.0), 0.23, Vector3(1.05, 0.88, 1.05), Color("#589A5C"))
		for kp in [Vector3(0.28, 0.66, 0.18), Vector3(-0.24, 0.70, 0.22), Vector3(0.14, 0.85, 0.20), Vector3(-0.14, 0.85, -0.14), Vector3(-0.22, 0.56, -0.18), Vector3(0.24, 0.58, -0.16), Vector3(0.02, 0.98, 0.10), Vector3(0.0, 0.62, 0.34)]:
			_add_m7_sphere_scaled(root, kp, 0.088, Vector3(1.0, 1.08, 1.0), Color("#FF9B24"))
		return true
	if item_id == "furn_spring_dumpling_platter":
		# Celadon round porcelain plate + 6 plump crescent white dumplings + glossy soy dipping dish & steam!
		_add_m7_cyl(root, Vector3(0.0, 0.04, 0.0), 0.36, 0.28, 0.065, Color("#B4D6C4"), Vector3.ZERO, 16)
		_add_m7_cyl(root, Vector3(0.0, 0.065, 0.0), 0.30, 0.30, 0.028, Color("#FAF6EB"), Vector3.ZERO, 16)
		for di in range(6):
			var ang := float(di) * TAU / 6.0
			var dp := Vector3(cos(ang) * 0.17, 0.115, sin(ang) * 0.17)
			_add_m7_sphere_scaled(root, dp, 0.068, Vector3(1.42, 0.82, 0.85), Color("#FAF0D6"), Vector3(0.0, rad_to_deg(-ang) + 90.0, 0.0))
			_add_m7_petal_box(root, dp + Vector3(0.0, 0.042, 0.0), Vector3(0.13, 0.022, 0.025), Color("#EEDCB8"), Vector3(0.0, rad_to_deg(-ang) + 90.0, 0.0))
		_add_m7_cyl(root, Vector3(0.0, 0.095, 0.0), 0.072, 0.056, 0.045, Color("#FAF6EB"), Vector3.ZERO, 12)
		_add_m7_cyl(root, Vector3(0.0, 0.112, 0.0), 0.055, 0.055, 0.018, Color("#5E3426"), Vector3.ZERO, 10)
		_attach_coffee_steam_quads(root, Vector3(0.0, 0.30, 0.0), 0.82)
		return true
	if item_id == "furn_spring_couplet_screen":
		# Dark walnut 3-panel folding screen w/ crimson couplet scrolls & diamond golden Fu plaque!
		for sx in [-0.36, 0.0, 0.36]:
			_add_m7_petal_box(root, Vector3(sx, 0.48, 0.0 if sx == 0.0 else 0.05), Vector3(0.32, 0.92, 0.05), Color("#5E3E2E"))
			_add_m7_petal_box(root, Vector3(sx, 0.48, 0.035 if sx == 0.0 else 0.085), Vector3(0.24, 0.78, 0.02), Color("#FAF0DC"))
		_add_m7_petal_box(root, Vector3(-0.36, 0.48, 0.10), Vector3(0.11, 0.62, 0.02), Color("#D6443C"))
		_add_m7_petal_box(root, Vector3(0.36, 0.48, 0.10), Vector3(0.11, 0.62, 0.02), Color("#D6443C"))
		_add_m7_petal_box(root, Vector3(0.0, 0.54, 0.055), Vector3(0.18, 0.18, 0.02), Color("#D6443C"), Vector3(0.0, 0.0, 45.0))
		_add_m7_petal_box(root, Vector3(0.0, 0.54, 0.070), Vector3(0.09, 0.09, 0.02), Color("#F8D466"), Vector3(0.0, 0.0, 45.0))
		return true
	if item_id == "hat_lion_dance_hood":
		# Sculpted auspicious lion-dance hood: crimson crown, fluffy cream mane, big gold eyes, horn & pom-pom!
		_add_m7_petal_box(root, Vector3(0.0, 0.22, 0.0), Vector3(0.42, 0.36, 0.38), Color("#DE4B40"))
		_add_m7_petal_box(root, Vector3(0.0, 0.06, 0.0), Vector3(0.46, 0.10, 0.42), Color("#FAF4E6"))
		_add_m7_petal_box(root, Vector3(0.0, 0.39, 0.04), Vector3(0.24, 0.10, 0.22), Color("#F8D466"))
		for sx in [-0.12, 0.12]:
			_add_m7_cyl(root, Vector3(sx, 0.26, 0.19), 0.065, 0.065, 0.05, Color("#FAF4E6"), Vector3(90.0, 0.0, 0.0))
			_add_m7_cyl(root, Vector3(sx, 0.26, 0.215), 0.035, 0.035, 0.04, Color("#2F2B25"), Vector3(90.0, 0.0, 0.0))
			_add_m7_petal_box(root, Vector3(sx * 1.5, 0.42, -0.02), Vector3(0.10, 0.10, 0.06), Color("#F2C44E"))
		_add_m7_cyl(root, Vector3(0.0, 0.16, 0.21), 0.06, 0.06, 0.06, Color("#8FD6A0"))
		return true
	if item_id == "furn_spring_lion_arch":
		# Grand crimson & gold Chinese ceremonial archway with upturned eaves, Fu medallion & twin lanterns!
		for sx in [-0.78, 0.78]:
			_add_m7_cyl(root, Vector3(sx, 0.76, 0.0), 0.13, 0.15, 1.52, Color("#CC3E36"))
			_add_m7_petal_box(root, Vector3(sx, 0.10, 0.0), Vector3(0.38, 0.20, 0.38), Color("#D8CFC2"))
			_add_m7_cyl(root, Vector3(sx * 0.74, 1.18, 0.14), 0.10, 0.10, 0.18, Color("#F25C48"))
		_add_m7_petal_box(root, Vector3(0.0, 1.44, 0.0), Vector3(2.05, 0.22, 0.34), Color("#B83630"))
		_add_m7_petal_box(root, Vector3(0.0, 1.66, 0.0), Vector3(2.36, 0.16, 0.48), Color("#F2C44E"))
		_add_m7_petal_box(root, Vector3(0.0, 1.84, 0.0), Vector3(1.56, 0.14, 0.40), Color("#D9473E"))
		_add_m7_petal_box(root, Vector3(0.0, 1.44, 0.19), Vector3(0.28, 0.28, 0.05), Color("#F8D466"), Vector3(0.0, 0.0, 45.0))
		return true
	if item_id == "furn_spring_rice_cake_box":
		# Octagonal red-lacquer New Year sweet & rice cake tray filled with gold/jade/cream treats!
		_add_m7_cyl(root, Vector3(0.0, 0.10, 0.0), 0.30, 0.28, 0.18, Color("#C93E36"))
		_add_m7_cyl(root, Vector3(0.0, 0.19, 0.0), 0.27, 0.27, 0.04, Color("#F2C44E"))
		_add_m7_petal_box(root, Vector3(-0.09, 0.23, 0.05), Vector3(0.11, 0.07, 0.11), Color("#FAF0D4"))
		_add_m7_petal_box(root, Vector3(0.09, 0.23, 0.05), Vector3(0.11, 0.07, 0.11), Color("#F4B852"))
		_add_m7_petal_box(root, Vector3(0.0, 0.23, -0.09), Vector3(0.12, 0.07, 0.10), Color("#E66E5A"))
		return true
	if item_id in ["furn_spooky_arch", "furn_new_year_arch"]:
		var pillar_c := Color("#F8D466") if item_id == "furn_new_year_arch" else Color("#E88A3E")
		var trim_c := Color("#F08A5D") if item_id == "furn_new_year_arch" else Color("#5E4438")
		_add_m7_petal_box(root, Vector3(-0.78, 0.72, 0.0), Vector3(0.28, 1.44, 0.28), pillar_c)
		_add_m7_petal_box(root, Vector3(0.78, 0.72, 0.0), Vector3(0.28, 1.44, 0.28), pillar_c)
		_add_m7_petal_box(root, Vector3(0.0, 1.48, 0.0), Vector3(1.94, 0.30, 0.32), pillar_c)
		_add_m7_petal_box(root, Vector3(0.0, 1.68, 0.0), Vector3(0.56, 0.22, 0.36), trim_c)
		return true
	if item_id == "rug_fish_medallion":
		# Genuine CIRCULAR braided ocean-tide medallion rug with raised cream-gold swimming fish emblem!
		_add_m7_cyl(root, Vector3(0.0, 0.018, 0.0), 1.04, 1.06, 0.036, Color("#2E5C8A"), Vector3.ZERO, 20)
		_add_m7_cyl(root, Vector3(0.0, 0.025, 0.0), 0.88, 0.88, 0.038, Color("#F6EFE0"), Vector3.ZERO, 20)
		_add_m7_cyl(root, Vector3(0.0, 0.031, 0.0), 0.74, 0.74, 0.038, Color("#56A6C8"), Vector3.ZERO, 20)
		# Crisp sculpted swimming fish motif across the round medallion center
		_add_m7_sphere_scaled(root, Vector3(0.08, 0.056, 0.0), 0.28, Vector3(1.55, 0.12, 0.86), Color("#FAF2DC"))
		_add_m7_petal_box(root, Vector3(-0.36, 0.056, -0.10), Vector3(0.28, 0.032, 0.13), Color("#F0B850"), Vector3(0.0, 28.0, 0.0))
		_add_m7_petal_box(root, Vector3(-0.36, 0.056, 0.10), Vector3(0.28, 0.032, 0.13), Color("#F0B850"), Vector3(0.0, -28.0, 0.0))
		_add_m7_petal_box(root, Vector3(0.04, 0.056, -0.26), Vector3(0.30, 0.028, 0.10), Color("#F0B850"), Vector3(0.0, -10.0, 0.0))
		_add_m7_petal_box(root, Vector3(0.06, 0.056, 0.24), Vector3(0.22, 0.028, 0.09), Color("#F0B850"), Vector3(0.0, 12.0, 0.0))
		# Dark navy eye dot + gentle wave accent bars
		_add_m7_cyl(root, Vector3(0.28, 0.064, -0.05), 0.055, 0.055, 0.028, Color("#2A425E"), Vector3.ZERO, 10)
		_add_m7_petal_box(root, Vector3(0.0, 0.053, 0.48), Vector3(0.56, 0.022, 0.065), Color("#B8E4F0"))
		_add_m7_petal_box(root, Vector3(0.0, 0.053, -0.48), Vector3(0.56, 0.022, 0.065), Color("#B8E4F0"))
		return true
	if item_id == "rug_harvest_hearth":
		# Warm autumn woven plaid hearth rug (terracotta, harvest ochre & cream tartan + cream fringes!)
		_add_m7_petal_box(root, Vector3(0.0, 0.020, 0.0), Vector3(1.96, 0.040, 1.44), Color("#B65238"))
		_add_m7_petal_box(root, Vector3(0.0, 0.026, 0.0), Vector3(1.74, 0.038, 1.24), Color("#CC6642"))
		# Woven plaid grid bands (explicit "织格" tartan weave readable at 32x32!)
		for pz in [-0.36, 0.0, 0.36]:
			_add_m7_petal_box(root, Vector3(0.0, 0.042, pz), Vector3(1.76, 0.020, 0.13), Color("#EAB64E"))
		for px in [-0.52, 0.0, 0.52]:
			_add_m7_petal_box(root, Vector3(px, 0.046, 0.0), Vector3(0.14, 0.020, 1.26), Color("#F6EAD2"))
		# Dark cinnamon intersection weave accents
		for px in [-0.52, 0.0, 0.52]:
			for pz in [-0.36, 0.0, 0.36]:
				_add_m7_petal_box(root, Vector3(px, 0.052, pz), Vector3(0.14, 0.016, 0.13), Color("#863E2A"))
		# Cream woven end-fringe tassels along left (-X) and right (+X) edges
		for side_x in [-1.03, 1.03]:
			for fi in range(-4, 5):
				_add_m7_petal_box(root, Vector3(side_x, 0.016, float(fi) * 0.155), Vector3(0.16, 0.020, 0.065), Color("#F2E4C8"))
		return true
	if item_id in ["furn_outdoor_picnic_set", "furn_sakura_petal_pile", "rug_ladybug_meadow"]:
		_add_m7_petal_box(root, Vector3(0.0, 0.025, 0.0), Vector3(1.36, 0.05, 1.36), main_c)
		_add_m7_petal_box(root, Vector3(0.0, 0.045, 0.0), Vector3(1.06, 0.03, 1.06), Color("#FAF4E6"))
		if item_id == "furn_outdoor_picnic_set":
			_add_m7_petal_box(root, Vector3(-0.28, 0.18, -0.18), Vector3(0.36, 0.24, 0.28), Color("#C4976B"))
			_add_m7_cyl(root, Vector3(0.24, 0.14, 0.16), 0.12, 0.12, 0.14, Color("#F9BFD0"))
		return true
	if item_id in ["furn_cherry_blossom_bonsai", "furn_cherry_blossom_branches", "furn_cherry_blossom_pond_stone"]:
		if IslePlant3DScript.build_botanical_furniture(root, item_id, catalog):
			return true
	if item_id == "furn_blossom_viewing_lantern":
		_add_m7_petal_box(root, Vector3(0.0, 0.12, 0.0), Vector3(0.46, 0.24, 0.46), Color("#A8A39A"))
		_add_m7_cyl(root, Vector3(0.0, 0.42, 0.0), 0.10, 0.14, 0.38, Color("#7A5944"))
		_add_m7_petal_box(root, Vector3(0.0, 0.68, 0.0), Vector3(0.52, 0.30, 0.52), Color("#F7C4D4"))
		_add_m7_petal_box(root, Vector3(0.14, 0.78, -0.08), Vector3(0.32, 0.22, 0.32), Color("#FCE4EC"))
		return true
	if item_id in ["furn_spooky_carriage", "furn_festive_sleigh"]:
		_add_m7_petal_box(root, Vector3(0.0, 0.24, 0.0), Vector3(1.26, 0.34, 0.76), main_c)
		_add_m7_petal_box(root, Vector3(-0.36, 0.52, 0.0), Vector3(0.44, 0.38, 0.68), Color("#F8D466"))
		_add_m7_petal_box(root, Vector3(0.26, 0.48, 0.0), Vector3(0.40, 0.30, 0.44), Color("#FAF4E6"))
		_add_m7_petal_box(root, Vector3(0.0, 0.06, -0.34), Vector3(1.38, 0.08, 0.08), Color("#5E4438"))
		_add_m7_petal_box(root, Vector3(0.0, 0.06, 0.34), Vector3(1.38, 0.08, 0.08), Color("#5E4438"))
		return true
	if item_id == "hat_nye_silk_top":
		# Classic tall NYE Silk Top Hat: wide flat brim + tall royal navy silk crown + gold band!
		_add_m7_cyl(root, Vector3(0.0, 0.05, 0.0), 0.30, 0.30, 0.05, Color("#3E497A"))
		_add_m7_cyl(root, Vector3(0.0, 0.11, 0.0), 0.19, 0.19, 0.07, Color("#F8D466"))
		_add_m7_cyl(root, Vector3(0.0, 0.28, 0.0), 0.18, 0.17, 0.30, Color("#526099"))
		_add_m7_petal_box(root, Vector3(0.0, 0.11, 0.19), Vector3(0.09, 0.07, 0.04), Color("#FAF4E6"))
		return true
	if item_id in ["hat_bopper_star", "hat_bopper_heart"]:
		# Curved headband arch + dual spring antennae + glowing Star or Heart bobbers!
		var bob_c := Color("#F8D466") if item_id == "hat_bopper_star" else Color("#F48AA8")
		_add_m7_petal_box(root, Vector3(-0.18, 0.10, 0.0), Vector3(0.06, 0.20, 0.06), Color("#4E3C32"), Vector3(0.0, 0.0, -16.0))
		_add_m7_petal_box(root, Vector3(0.18, 0.10, 0.0), Vector3(0.06, 0.20, 0.06), Color("#4E3C32"), Vector3(0.0, 0.0, 16.0))
		_add_m7_petal_box(root, Vector3(0.0, 0.22, 0.0), Vector3(0.32, 0.06, 0.06), Color("#4E3C32"))
		for sx in [-0.12, 0.12]:
			_add_m7_cyl(root, Vector3(sx, 0.33, 0.0), 0.018, 0.018, 0.20, Color("#D8CFC2"))
			if item_id == "hat_bopper_star":
				_add_m7_petal_box(root, Vector3(sx, 0.46, 0.0), Vector3(0.14, 0.05, 0.05), bob_c)
				_add_m7_petal_box(root, Vector3(sx, 0.46, 0.0), Vector3(0.05, 0.14, 0.05), bob_c)
			else:
				_add_m7_petal_box(root, Vector3(sx - 0.03, 0.48, 0.0), Vector3(0.07, 0.07, 0.05), bob_c)
				_add_m7_petal_box(root, Vector3(sx + 0.03, 0.48, 0.0), Vector3(0.07, 0.07, 0.05), bob_c)
				_add_m7_petal_box(root, Vector3(sx, 0.43, 0.0), Vector3(0.07, 0.07, 0.05), bob_c, Vector3(0.0, 0.0, 45.0))
		return true
	if item_id == "furn_harvest_casserole":
		# Gleaming hammered copper cauldron brimming with creamy golden autumn soup, brass handles & propped copper lid!
		# Base & plump copper pot body
		_add_m7_cyl(root, Vector3(0.0, 0.04, 0.0), 0.23, 0.20, 0.08, Color("#A4542E"), Vector3.ZERO, 14, 0.42)
		_add_m7_cyl(root, Vector3(0.0, 0.18, 0.0), 0.29, 0.24, 0.24, Color("#D67A44"), Vector3.ZERO, 16, 0.44)
		_add_m7_cyl(root, Vector3(0.0, 0.30, 0.0), 0.31, 0.30, 0.045, Color("#EE9E64"), Vector3.ZERO, 16, 0.48)
		# Rich creamy golden-pumpkin warm soup surface + carrot/herb garnishes
		_add_m7_cyl(root, Vector3(0.0, 0.305, 0.0), 0.26, 0.26, 0.035, Color("#F4B84A"), Vector3.ZERO, 14)
		_add_m7_cyl(root, Vector3(0.0, 0.324, 0.02), 0.13, 0.13, 0.018, Color("#FAF0D2"), Vector3.ZERO, 10)
		_add_m7_sphere_scaled(root, Vector3(-0.09, 0.33, 0.07), 0.048, Vector3(1.0, 0.55, 1.0), Color("#E66E36"))
		_add_m7_sphere_scaled(root, Vector3(0.10, 0.33, -0.05), 0.045, Vector3(1.0, 0.55, 1.0), Color("#E66E36"))
		_add_m7_petal_box(root, Vector3(0.04, 0.335, 0.08), Vector3(0.09, 0.022, 0.05), Color("#5DA654"), Vector3(0.0, 24.0, 0.0))
		_add_m7_petal_box(root, Vector3(-0.06, 0.335, -0.08), Vector3(0.08, 0.022, 0.045), Color("#6EB862"), Vector3(0.0, -32.0, 0.0))
		# Twin arched golden brass handles on -X and +X
		for hs in [-1.0, 1.0]:
			_add_m7_petal_box(root, Vector3(hs * 0.34, 0.25, 0.0), Vector3(0.09, 0.04, 0.13), Color("#F0C454"), Vector3.ZERO, Color(0, 0, 0, 0), 0.0, 0.55)
		# Slightly propped domed copper lid resting at rear edge so BOTH copper lid & warm soup shine!
		_add_m7_cyl(root, Vector3(0.0, 0.39, -0.18), 0.24, 0.28, 0.055, Color("#DC844C"), Vector3(38.0, 0.0, 0.0), 14, 0.48)
		_add_m7_cyl(root, Vector3(0.0, 0.44, -0.21), 0.06, 0.06, 0.065, Color("#F6CC58"), Vector3(38.0, 0.0, 0.0), 10, 0.58)
		_attach_coffee_steam_quads(root, Vector3(0.0, 0.46, 0.04), 0.85)
		return true
	if item_id == "furn_harvest_wheat_decor":
		if IslePlant3DScript.build_botanical_furniture(root, item_id, catalog):
			return true
	if item_id == "furn_harvest_cornucopia":
		# Sculpted curved woven wicker Horn-of-Plenty overflowing with colorful pumpkin, apples, grapes & wheat!
		# Stepped curved woven horn body (widest at +X mouth, spiraling up & back toward -X tip)
		_add_m7_cyl(root, Vector3(0.02, 0.22, 0.0), 0.24, 0.20, 0.14, Color("#C99252"), Vector3(0.0, 0.0, -78.0), 14)
		_add_m7_cyl(root, Vector3(0.09, 0.22, 0.0), 0.265, 0.255, 0.06, Color("#DFAA66"), Vector3(0.0, 0.0, -82.0), 14)
		_add_m7_cyl(root, Vector3(-0.10, 0.24, -0.01), 0.20, 0.15, 0.16, Color("#AC773E"), Vector3(0.0, 0.0, -64.0), 12)
		_add_m7_cyl(root, Vector3(-0.22, 0.29, -0.02), 0.15, 0.10, 0.16, Color("#C48D4E"), Vector3(0.0, 0.0, -44.0), 12)
		_add_m7_cyl(root, Vector3(-0.31, 0.37, -0.03), 0.10, 0.06, 0.15, Color("#9E6B36"), Vector3(0.0, 0.0, -16.0), 10)
		_add_m7_cyl(root, Vector3(-0.33, 0.47, -0.03), 0.06, 0.022, 0.12, Color("#BC864A"), Vector3(0.0, 0.0, 22.0), 10)
		# Dark shaded interior mouth cavity
		_add_m7_cyl(root, Vector3(0.08, 0.22, 0.0), 0.20, 0.20, 0.04, Color("#5E3E28"), Vector3(0.0, 0.0, -82.0), 12)
		# Overflowing harvest bounty spilling out of the wide mouth (+X/+Z):
		# 1) Plump ribbed orange pumpkin with green stem
		_add_m7_sphere_scaled(root, Vector3(0.20, 0.15, 0.08), 0.135, Vector3(1.06, 0.84, 1.06), Color("#EC8234"))
		_add_m7_cyl(root, Vector3(0.20, 0.27, 0.08), 0.022, 0.030, 0.07, Color("#568E48"))
		# 2) Glossy crimson autumn apples
		_add_m7_sphere_scaled(root, Vector3(0.18, 0.29, -0.04), 0.082, Vector3(1.0, 0.94, 1.0), Color("#DC4A42"))
		_add_m7_sphere_scaled(root, Vector3(0.32, 0.11, -0.04), 0.078, Vector3(1.0, 0.94, 1.0), Color("#E2564A"))
		# 3) Golden pear / squash
		_add_m7_sphere_scaled(root, Vector3(0.26, 0.20, -0.11), 0.082, Vector3(0.88, 1.15, 0.88), Color("#F2C84E"), Vector3(0.0, 0.0, -24.0))
		# 4) Deep purple autumn grape cluster tumbling forward
		for gp in [Vector3(0.31, 0.15, 0.15), Vector3(0.36, 0.10, 0.12), Vector3(0.34, 0.11, 0.19), Vector3(0.39, 0.08, 0.16)]:
			_add_m7_sphere_scaled(root, gp, 0.045, Vector3.ONE, Color("#7E5098"))
		# 5) Crisp emerald harvest leaves & golden wheat sprig
		_add_m7_petal_box(root, Vector3(0.14, 0.34, 0.09), Vector3(0.14, 0.025, 0.08), Color("#62A854"), Vector3(18.0, 24.0, -18.0))
		_add_m7_petal_box(root, Vector3(0.22, 0.34, -0.10), Vector3(0.16, 0.03, 0.06), Color("#F4CC58"), Vector3(-12.0, -18.0, 28.0))
		return true
	if item_id == "furn_harvest_feast_table":
		# Long oak autumn feast banquet table with cream runner & golden centerpiece roast!
		_add_m7_petal_box(root, Vector3(0.0, 0.30, 0.0), Vector3(0.68, 0.07, 0.42), Color("#9E663C"))
		_add_m7_petal_box(root, Vector3(0.0, 0.345, 0.0), Vector3(0.64, 0.02, 0.18), Color("#FAF0DC"))
		for lx_t in [-0.26, 0.26]:
			for lz_t in [-0.14, 0.14]:
				_add_m7_petal_box(root, Vector3(lx_t, 0.14, lz_t), Vector3(0.07, 0.28, 0.07), Color("#7D4E2E"))
		_add_m7_cyl(root, Vector3(0.0, 0.39, 0.0), 0.12, 0.10, 0.06, Color("#E6B04E"))
		_add_m7_cyl(root, Vector3(-0.18, 0.38, 0.0), 0.05, 0.05, 0.06, Color("#E88A3E"))
		_add_m7_cyl(root, Vector3(0.18, 0.38, 0.0), 0.04, 0.05, 0.08, Color("#DFB553"))
		return true
	if item_id == "furn_harvest_chair":
		# Warm oak harvest dining chair with slatted backrest & terracotta seat cushion!
		_add_m7_petal_box(root, Vector3(0.0, 0.24, 0.0), Vector3(0.36, 0.06, 0.34), Color("#A66D42"))
		_add_m7_petal_box(root, Vector3(0.0, 0.285, 0.0), Vector3(0.30, 0.04, 0.28), Color("#D8724A"))
		for lx_c in [-0.13, 0.13]:
			for lz_c in [-0.12, 0.12]:
				_add_m7_petal_box(root, Vector3(lx_c, 0.12, lz_c), Vector3(0.055, 0.24, 0.055), Color("#7E4E2E"))
		_add_m7_petal_box(root, Vector3(-0.13, 0.44, -0.13), Vector3(0.055, 0.38, 0.055), Color("#7E4E2E"))
		_add_m7_petal_box(root, Vector3(0.13, 0.44, -0.13), Vector3(0.055, 0.38, 0.055), Color("#7E4E2E"))
		_add_m7_petal_box(root, Vector3(0.0, 0.56, -0.13), Vector3(0.32, 0.08, 0.05), Color("#A66D42"))
		_add_m7_petal_box(root, Vector3(0.0, 0.42, -0.13), Vector3(0.28, 0.06, 0.04), Color("#C28754"))
		return true
	if item_id == "furn_harvest_table_setting":
		# Autumn fine-dining table place setting: woven placemat, layered porcelain plates, folded crimson napkin, silver cutlery, gold goblet & mini gourd!
		_add_m7_petal_box(root, Vector3(0.0, 0.018, 0.0), Vector3(0.64, 0.028, 0.44), Color("#C98648"))
		_add_m7_petal_box(root, Vector3(0.0, 0.026, 0.0), Vector3(0.56, 0.022, 0.36), Color("#E6B872"))
		# Layered porcelain dinner plate + golden autumn soup bowl
		_add_m7_cyl(root, Vector3(-0.04, 0.055, 0.02), 0.175, 0.135, 0.042, Color("#FAF6EC"), Vector3.ZERO, 16)
		_add_m7_cyl(root, Vector3(-0.04, 0.078, 0.02), 0.125, 0.095, 0.042, Color("#E8B44C"), Vector3.ZERO, 14)
		_add_m7_cyl(root, Vector3(-0.04, 0.096, 0.02), 0.105, 0.105, 0.020, Color("#FAF4E4"), Vector3.ZERO, 14)
		# Folded crimson-berry napkin on left + silver fork & knife
		_add_m7_petal_box(root, Vector3(-0.24, 0.052, 0.03), Vector3(0.10, 0.036, 0.24), Color("#D44E46"))
		_add_m7_petal_box(root, Vector3(-0.24, 0.072, 0.03), Vector3(0.105, 0.016, 0.04), Color("#F2C44E"))
		_add_m7_petal_box(root, Vector3(0.16, 0.046, 0.05), Vector3(0.026, 0.018, 0.22), Color("#DCE4EE"), Vector3.ZERO, Color(0, 0, 0, 0), 0.0, 0.55)
		# Tall gleaming golden goblet + cute mini autumn pumpkin accent
		_add_m7_cyl(root, Vector3(0.22, 0.05, -0.09), 0.052, 0.058, 0.025, Color("#DFB042"), Vector3.ZERO, 12, 0.52)
		_add_m7_cyl(root, Vector3(0.22, 0.12, -0.09), 0.020, 0.022, 0.12, Color("#DFB042"), Vector3.ZERO, 10, 0.52)
		_add_m7_cyl(root, Vector3(0.22, 0.22, -0.09), 0.072, 0.046, 0.11, Color("#F6CC58"), Vector3.ZERO, 12, 0.56)
		_add_m7_sphere_scaled(root, Vector3(-0.18, 0.082, -0.12), 0.062, Vector3(1.12, 0.85, 1.12), Color("#EC8234"))
		_add_m7_cyl(root, Vector3(-0.18, 0.14, -0.12), 0.014, 0.018, 0.04, Color("#5A9248"))
		return true
	if item_id == "furn_harvest_hearth":
		# Cozy cottage autumn red-brick hearth fireplace (world scale ~2.4m wide x 1.95m tall for fp [6,3])
		# with distinct brick masonry, oak mantel, mini pumpkins, brass candle & toggleable HearthFlame!
		# Stone hearth base plinth
		_add_m7_petal_box(root, Vector3(0.0, 0.09, 0.08), Vector3(2.44, 0.18, 1.16), Color("#B8AA96"))
		# Main warm red-brick masonry body
		_add_m7_petal_box(root, Vector3(0.0, 0.68, 0.0), Vector3(2.24, 1.06, 0.92), Color("#B65842"))
		# Alternating raised brick corner quoins & masonry accents so brick texture pops at 32x32!
		for by_i in range(4):
			var by := 0.28 + float(by_i) * 0.24
			var bcol := Color("#C96A4E") if (by_i % 2 == 0) else Color("#9C4836")
			_add_m7_petal_box(root, Vector3(-0.92, by, 0.45), Vector3(0.42, 0.16, 0.08), bcol)
			_add_m7_petal_box(root, Vector3(0.92, by, 0.45), Vector3(0.42, 0.16, 0.08), bcol)
		# Dark shaded firebox alcove + split oak firewood logs
		_add_m7_petal_box(root, Vector3(0.0, 0.55, 0.14), Vector3(1.26, 0.78, 0.68), Color("#3E2C28"))
		_add_m7_petal_box(root, Vector3(0.0, 0.94, 0.45), Vector3(1.38, 0.14, 0.10), Color("#D2C4AE"))
		_add_m7_cyl(root, Vector3(-0.14, 0.25, 0.30), 0.085, 0.085, 0.64, Color("#7A4D30"), Vector3(0.0, 18.0, 90.0))
		_add_m7_cyl(root, Vector3(0.14, 0.25, 0.32), 0.085, 0.085, 0.62, Color("#684028"), Vector3(0.0, -22.0, 90.0))
		# Named HearthFlame node so indoor interact can cleanly extinguish / relight the fire!
		var flame_node := Node3D.new()
		flame_node.name = "HearthFlame"
		flame_node.position = Vector3(0.0, 0.32, 0.40)
		_add_m7_sphere_scaled(flame_node, Vector3(0.0, 0.22, 0.0), 0.30, Vector3(1.20, 1.38, 0.82), Color("#F47428"), Vector3.ZERO, Color("#FF7C2C"), 1.05)
		_add_m7_sphere_scaled(flame_node, Vector3(-0.18, 0.15, 0.04), 0.18, Vector3(0.95, 1.28, 0.80), Color("#FA9A38"), Vector3.ZERO, Color("#FFA43E"), 0.95)
		_add_m7_sphere_scaled(flame_node, Vector3(0.06, 0.19, 0.08), 0.20, Vector3(0.98, 1.24, 0.75), Color("#FFE26A"), Vector3.ZERO, Color("#FFDC5E"), 1.15)
		root.add_child(flame_node)
		# Heavy warm oak mantel shelf + autumn mantel decor (mini pumpkins, greenery & brass candle)
		_add_m7_petal_box(root, Vector3(0.0, 1.26, 0.06), Vector3(2.48, 0.16, 1.08), Color("#7C4E30"))
		_add_m7_sphere_scaled(root, Vector3(-0.78, 1.44, 0.22), 0.14, Vector3(1.15, 0.82, 1.15), Color("#EC8234"))
		_add_m7_sphere_scaled(root, Vector3(-0.56, 1.41, 0.28), 0.10, Vector3(1.10, 0.82, 1.10), Color("#F2D27A"))
		_add_m7_cyl(root, Vector3(0.76, 1.44, 0.22), 0.055, 0.075, 0.20, Color("#F2C44E"), Vector3.ZERO, 10, 0.55)
		_add_m7_cyl(root, Vector3(0.76, 1.60, 0.22), 0.042, 0.042, 0.14, Color("#FAF4E2"))
		_add_m7_sphere_scaled(root, Vector3(0.76, 1.70, 0.22), 0.038, Vector3(0.85, 1.35, 0.85), Color("#FFD864"), Vector3.ZERO, Color("#FFC84C"), 0.90)
		# Tapered red-brick upper chimney hood + warm stone cap
		_add_m7_petal_box(root, Vector3(0.0, 1.62, -0.08), Vector3(1.36, 0.58, 0.68), Color("#AA523E"))
		_add_m7_petal_box(root, Vector3(0.0, 1.94, -0.08), Vector3(1.50, 0.10, 0.78), Color("#C2B49E"))
		return true
	if item_id == "furn_harvest_platter":
		# Carved round footed warm-oak fruit platter piled high with vivid autumn fruits!
		_add_m7_cyl(root, Vector3(0.0, 0.035, 0.0), 0.20, 0.24, 0.06, Color("#7A4C2C"), Vector3.ZERO, 14)
		_add_m7_cyl(root, Vector3(0.0, 0.085, 0.0), 0.36, 0.26, 0.07, Color("#9E643A"), Vector3.ZERO, 16)
		_add_m7_cyl(root, Vector3(0.0, 0.115, 0.0), 0.31, 0.31, 0.03, Color("#CA9056"), Vector3.ZERO, 16)
		# Generous colorful autumn fruit pile:
		# Orange mini pumpkin, crimson apples, golden pear, purple grapes, green pear & fresh leaves
		_add_m7_sphere_scaled(root, Vector3(-0.10, 0.20, -0.04), 0.125, Vector3(1.10, 0.86, 1.10), Color("#EC8234"))
		_add_m7_cyl(root, Vector3(-0.10, 0.31, -0.04), 0.018, 0.024, 0.06, Color("#568E48"))
		_add_m7_sphere_scaled(root, Vector3(0.11, 0.20, 0.06), 0.095, Vector3(1.0, 0.95, 1.0), Color("#DC4640"))
		_add_m7_sphere_scaled(root, Vector3(-0.04, 0.19, 0.15), 0.082, Vector3(1.0, 0.95, 1.0), Color("#E65C4E"))
		_add_m7_sphere_scaled(root, Vector3(0.08, 0.22, -0.12), 0.092, Vector3(0.88, 1.18, 0.88), Color("#F2C84E"), Vector3(0.0, 0.0, -18.0))
		_add_m7_sphere_scaled(root, Vector3(-0.19, 0.18, 0.09), 0.075, Vector3(0.95, 1.08, 0.95), Color("#70B458"))
		for gp in [Vector3(0.18, 0.17, -0.02), Vector3(0.22, 0.15, 0.04), Vector3(0.20, 0.21, 0.02), Vector3(0.14, 0.16, 0.14)]:
			_add_m7_sphere_scaled(root, gp, 0.046, Vector3.ONE, Color("#80509C"))
		_add_m7_petal_box(root, Vector3(0.01, 0.29, 0.04), Vector3(0.13, 0.025, 0.07), Color("#5DA650"), Vector3(12.0, 26.0, -14.0))
		return true
	if item_id == "furn_anchor_statue":
		# Sculpted cast-iron harbor anchor on stone quay pedestal
		_add_m7_petal_box(root, Vector3(0.0, 0.08, 0.0), Vector3(0.56, 0.16, 0.44), Color("#B8B0A2"))
		_add_m7_cyl(root, Vector3(0.0, 0.56, 0.0), 0.055, 0.065, 0.82, Color("#4A505C"))
		_add_m7_petal_box(root, Vector3(0.0, 0.84, 0.0), Vector3(0.46, 0.08, 0.08), Color("#5E6674"))
		_add_m7_petal_box(root, Vector3(0.0, 0.24, 0.0), Vector3(0.54, 0.09, 0.09), Color("#4A505C"))
		_add_m7_petal_box(root, Vector3(-0.26, 0.34, 0.0), Vector3(0.09, 0.24, 0.09), Color("#4A505C"), Vector3(0.0, 0.0, 26.0))
		_add_m7_petal_box(root, Vector3(0.26, 0.34, 0.0), Vector3(0.09, 0.24, 0.09), Color("#4A505C"), Vector3(0.0, 0.0, -26.0))
		_add_m7_cyl(root, Vector3(0.0, 1.00, 0.0), 0.08, 0.08, 0.05, Color("#D8B058"), Vector3(90.0, 0.0, 0.0))
		return true
	if item_id == "furn_fish_cooler":
		# Sky-blue & crisp cream-white coastal insulated angler cooler with hinged lid, side handles, gold latches & fish badge!
		# Sturdy navy base rim & corner feet
		_add_m7_petal_box(root, Vector3(0.0, 0.045, 0.0), Vector3(0.76, 0.07, 0.48), Color("#2E5A82"))
		# Sky-blue insulated main body + lighter upper band
		_add_m7_petal_box(root, Vector3(0.0, 0.24, 0.0), Vector3(0.74, 0.34, 0.46), Color("#4498CE"))
		_add_m7_petal_box(root, Vector3(0.0, 0.37, 0.0), Vector3(0.76, 0.07, 0.48), Color("#62B4E4"))
		# Thick crisp ivory-white hinged insulated lid with molded top bevel
		_add_m7_petal_box(root, Vector3(0.0, 0.455, 0.0), Vector3(0.80, 0.105, 0.52), Color("#FAF7EE"))
		_add_m7_petal_box(root, Vector3(0.0, 0.515, 0.0), Vector3(0.66, 0.025, 0.38), Color("#EAE4D4"))
		# Molded white side carry handles on -X and +X
		for hs in [-1.0, 1.0]:
			_add_m7_petal_box(root, Vector3(hs * 0.40, 0.31, 0.0), Vector3(0.06, 0.055, 0.22), Color("#EEF2F5"))
			_add_m7_petal_box(root, Vector3(hs * 0.38, 0.35, 0.0), Vector3(0.04, 0.04, 0.16), Color("#C6D4E0"))
		# Front (+Z) dual golden snap latches + cute white/navy fish emblem decal!
		for lx in [-0.20, 0.20]:
			_add_m7_petal_box(root, Vector3(lx, 0.39, 0.255), Vector3(0.08, 0.09, 0.035), Color("#F2C858"))
		_add_m7_sphere_scaled(root, Vector3(0.03, 0.22, 0.24), 0.075, Vector3(1.55, 0.85, 0.28), Color("#FAF7EE"))
		_add_m7_petal_box(root, Vector3(-0.11, 0.22, 0.24), Vector3(0.08, 0.10, 0.025), Color("#FAF7EE"), Vector3(0.0, 0.0, 45.0))
		_add_m7_cyl(root, Vector3(0.08, 0.23, 0.255), 0.022, 0.022, 0.02, Color("#2A4868"), Vector3(90.0, 0.0, 0.0))
		return true
	if item_id == "furn_marine_pop_lamp":
		# Vibrant Coral-Pop nautical table lamp: sea-teal ceramic globe base + coral sprig + scalloped coral-pink pop shade!
		_add_m7_cyl(root, Vector3(0.0, 0.04, 0.0), 0.18, 0.21, 0.07, Color("#357D8C"), Vector3.ZERO, 14)
		_add_m7_sphere_scaled(root, Vector3(0.0, 0.18, 0.0), 0.16, Vector3(1.05, 0.88, 1.05), Color("#4FAEB8"))
		_add_m7_cyl(root, Vector3(0.0, 0.29, 0.0), 0.10, 0.12, 0.04, Color("#FAF4E6"), Vector3.ZERO, 12)
		# Cute coral-branch ornament rising beside the sea-teal ceramic base
		_add_m7_cyl(root, Vector3(0.14, 0.16, 0.10), 0.028, 0.038, 0.16, Color("#F0746A"), Vector3(12.0, 0.0, -24.0), 8)
		_add_m7_cyl(root, Vector3(0.19, 0.22, 0.12), 0.022, 0.028, 0.10, Color("#F48A7E"), Vector3(8.0, 0.0, -48.0), 8)
		# Warm brass neck stem
		_add_m7_cyl(root, Vector3(0.0, 0.38, 0.0), 0.042, 0.048, 0.18, Color("#EAC056"), Vector3.ZERO, 10, 0.52)
		# Coral-pink flared marine pop lampshade + aqua trim rings + ivory pop dots + warm glowing inner diffuser!
		_add_m7_cyl(root, Vector3(0.0, 0.58, 0.0), 0.18, 0.29, 0.28, Color("#EE6A64"), Vector3.ZERO, 14, 0.0, Color("#FF9480"), 0.34)
		_add_m7_cyl(root, Vector3(0.0, 0.45, 0.0), 0.298, 0.302, 0.036, Color("#4AC2C6"), Vector3.ZERO, 14)
		_add_m7_cyl(root, Vector3(0.0, 0.72, 0.0), 0.188, 0.192, 0.030, Color("#FAF4E6"), Vector3.ZERO, 14)
		for di in range(6):
			var da := float(di) * TAU / 6.0
			_add_m7_sphere_scaled(root, Vector3(cos(da) * 0.235, 0.58, sin(da) * 0.235), 0.044, Vector3.ONE, Color("#FAF4E6"))
		# Warm glowing inner bulb diffuser & pearl finial on top
		_add_m7_cyl(root, Vector3(0.0, 0.44, 0.0), 0.23, 0.23, 0.03, Color("#FFE088"), Vector3.ZERO, 12, 0.0, Color("#FFD26E"), 0.85)
		_add_m7_sphere_scaled(root, Vector3(0.0, 0.77, 0.0), 0.045, Vector3.ONE, Color("#F6CC58"), Vector3.ZERO, Color(0, 0, 0, 0), 0.0, 0.52)
		root.set_meta("emissive_glow", true)
		return true
	if item_id == "furn_fish_print":
		# Framed Japanese gyotaku (鱼拓) ink fish print on cream washi paper with vermilion hanko seal!
		# Natural cedar outer wood frame
		_add_m7_petal_box(root, Vector3(0.0, 0.38, 0.0), Vector3(0.84, 0.60, 0.055), Color("#7C5032"))
		# Warm ivory-cream washi paper canvas
		_add_m7_petal_box(root, Vector3(0.0, 0.38, 0.025), Vector3(0.72, 0.48, 0.028), Color("#F6EFE0"))
		# Subtle darker washi border mat line
		_add_m7_petal_box(root, Vector3(0.0, 0.38, 0.036), Vector3(0.66, 0.42, 0.012), Color("#EFE5CE"))
		# Bold deep sumi-indigo fish rubbing silhouette (+Z front face)
		var ink_c := Color("#2A3D56")
		var ink_hi := Color("#3D5574")
		_add_m7_sphere_scaled(root, Vector3(0.04, 0.39, 0.052), 0.145, Vector3(1.52, 0.72, 0.18), ink_c, Vector3(0.0, 0.0, 8.0))
		_add_m7_petal_box(root, Vector3(-0.21, 0.36, 0.052), Vector3(0.14, 0.075, 0.024), ink_c, Vector3(0.0, 0.0, 34.0))
		_add_m7_petal_box(root, Vector3(-0.21, 0.41, 0.052), Vector3(0.14, 0.075, 0.024), ink_c, Vector3(0.0, 0.0, -24.0))
		# Dorsal, pectoral & ventral fins
		_add_m7_petal_box(root, Vector3(0.02, 0.495, 0.052), Vector3(0.19, 0.065, 0.020), ink_hi, Vector3(0.0, 0.0, 12.0))
		_add_m7_petal_box(root, Vector3(0.01, 0.285, 0.052), Vector3(0.14, 0.055, 0.020), ink_hi, Vector3(0.0, 0.0, -8.0))
		# Washi pale eye ring + sumi pupil
		_add_m7_cyl(root, Vector3(0.18, 0.415, 0.062), 0.034, 0.034, 0.018, Color("#F6EFE0"), Vector3(90.0, 0.0, 0.0), 10)
		_add_m7_cyl(root, Vector3(0.185, 0.415, 0.068), 0.017, 0.017, 0.018, ink_c, Vector3(90.0, 0.0, 0.0), 8)
		# Crisp vermilion-red square hanko seal stamp in lower-right corner
		_add_m7_petal_box(root, Vector3(0.25, 0.24, 0.052), Vector3(0.075, 0.075, 0.020), Color("#D8463E"))
		return true
	if item_id == "furn_fish_doorplate":
		# Hand-carved wooden little-fish-shaped doorplate suspended from a hemp hanging cord!
		# Hanging brass peg & inverted-V natural hemp cord
		_add_m7_cyl(root, Vector3(0.0, 0.66, 0.02), 0.038, 0.038, 0.05, Color("#EAC465"), Vector3(90.0, 0.0, 0.0), 10, 0.52)
		_add_m7_cyl(root, Vector3(-0.11, 0.54, 0.02), 0.016, 0.016, 0.28, Color("#DFC492"), Vector3(0.0, 0.0, -34.0), 8)
		_add_m7_cyl(root, Vector3(0.11, 0.54, 0.02), 0.016, 0.016, 0.28, Color("#DFC492"), Vector3(0.0, 0.0, 34.0), 8)
		# Carved warm honey-oak fish silhouette plaque
		_add_m7_sphere_scaled(root, Vector3(0.05, 0.30, 0.02), 0.21, Vector3(1.42, 0.88, 0.24), Color("#C48448"))
		_add_m7_sphere_scaled(root, Vector3(0.05, 0.30, 0.052), 0.165, Vector3(1.36, 0.80, 0.14), Color("#DDA264"))
		# Carved flared wooden tail fin & dorsal/belly fins
		_add_m7_petal_box(root, Vector3(-0.27, 0.36, 0.02), Vector3(0.19, 0.10, 0.055), Color("#B4723A"), Vector3(0.0, 0.0, -28.0))
		_add_m7_petal_box(root, Vector3(-0.27, 0.24, 0.02), Vector3(0.19, 0.10, 0.055), Color("#B4723A"), Vector3(0.0, 0.0, 28.0))
		_add_m7_petal_box(root, Vector3(0.03, 0.47, 0.02), Vector3(0.22, 0.08, 0.048), Color("#B4723A"), Vector3(0.0, 0.0, -6.0))
		_add_m7_petal_box(root, Vector3(0.04, 0.13, 0.02), Vector3(0.16, 0.07, 0.048), Color("#B4723A"), Vector3(0.0, 0.0, 8.0))
		# Painted coastal sea-teal wave band & ivory nameplate bar across wooden fish body
		_add_m7_petal_box(root, Vector3(-0.02, 0.30, 0.072), Vector3(0.26, 0.11, 0.022), Color("#4E9EC0"))
		_add_m7_petal_box(root, Vector3(-0.02, 0.30, 0.084), Vector3(0.20, 0.045, 0.016), Color("#FAF4E6"))
		# Cute cream + dark-navy carved eye near head
		_add_m7_cyl(root, Vector3(0.21, 0.34, 0.072), 0.044, 0.044, 0.024, Color("#FAF4E6"), Vector3(90.0, 0.0, 0.0), 10)
		_add_m7_cyl(root, Vector3(0.22, 0.34, 0.082), 0.024, 0.024, 0.024, Color("#2A3B4E"), Vector3(90.0, 0.0, 0.0), 8)
		return true
	if item_id == "furn_fishing_rod_stand" or item_id == "furn_fish_drying_rack":
		_add_m7_petal_box(root, Vector3(0.0, 0.05, 0.0), Vector3(0.72, 0.10, 0.34), Color("#8B5E3C"))
		for sx in [-0.28, 0.28]:
			_add_m7_cyl(root, Vector3(sx, 0.46, 0.0), 0.04, 0.05, 0.84, Color("#6E462B"))
		_add_m7_cyl(root, Vector3(0.0, 0.82, 0.0), 0.03, 0.03, 0.68, Color("#A6754B"), Vector3(0.0, 0.0, 90.0))
		for rx in [-0.14, 0.14]:
			_add_m7_cyl(root, Vector3(rx, 0.56, 0.04), 0.02, 0.025, 0.96, Color("#C69B66"), Vector3(6.0, 0.0, 0.0))
		return true
	if item_id in ["furn_spooky_lantern_set", "furn_spooky_tower"]:
		_add_m7_cyl(root, Vector3(0.0, 0.10, 0.0), 0.16, 0.20, 0.18, Color("#5E4438"))
		_add_m7_cyl(root, Vector3(0.0, 0.32, 0.0), 0.05, 0.06, 0.28, Color("#D8B058"))
		_add_m7_cyl(root, Vector3(0.0, 0.52, 0.0), 0.14, 0.24, 0.22, main_c, Vector3.ZERO, 12, 0.0, Color("#FFBF74"), 0.55)
		return true
	if item_id in ["furn_butterfly_wall_art", "furn_spider_doorplate", "furn_festive_stocking", "furn_festive_wreath", "photo_xueling"]:
		_add_m7_petal_box(root, Vector3(0.0, 0.34, 0.0), Vector3(0.62, 0.46, 0.06), Color("#6E462B"))
		_add_m7_petal_box(root, Vector3(0.0, 0.34, 0.035), Vector3(0.50, 0.34, 0.03), Color("#FAF4E6"))
		_add_m7_petal_box(root, Vector3(0.0, 0.34, 0.055), Vector3(0.28, 0.16, 0.02), main_c)
		return true
	if item_id == "furn_nye_noodles":
		_add_m7_cyl(root, Vector3(0.0, 0.12, 0.0), 0.24, 0.16, 0.20, Color("#3E383C"))
		_add_m7_cyl(root, Vector3(0.0, 0.21, 0.0), 0.21, 0.21, 0.03, Color("#D8A658"))
		_add_m7_petal_box(root, Vector3(0.04, 0.23, 0.0), Vector3(0.18, 0.03, 0.06), Color("#6E9E56"))
		_attach_coffee_steam_quads(root, Vector3(0.0, 0.36, 0.0), 0.88)
		return true
	if item_id.begins_with("furn_spooky_") or item_id == "furn_pumpkin_throne":
		if item_id == "furn_spooky_table":
			_add_m7_cyl(root, Vector3(0.0, 0.36, 0.0), 0.48, 0.48, 0.08, Color("#6E442C"))
			_add_m7_cyl(root, Vector3(0.0, 0.18, 0.0), 0.12, 0.18, 0.34, Color("#4E3226"))
		elif item_id == "furn_pumpkin_throne":
			_add_m7_petal_box(root, Vector3(0.0, 0.26, 0.0), Vector3(0.54, 0.12, 0.48), Color("#5E3A28"))
			_add_m7_petal_box(root, Vector3(0.0, 0.56, -0.20), Vector3(0.52, 0.54, 0.10), main_c)
			_add_m7_petal_box(root, Vector3(0.0, 0.34, 0.0), Vector3(0.44, 0.06, 0.40), Color("#F8D466"))
		else:
			_build_ribbed_pumpkin(root, Vector3(0.0, 0.22, 0.0), 0.24, main_c)
		return true
	if item_id.begins_with("furn_artisanal_") or item_id.begins_with("furn_termite_") or item_id.begins_with("furn_toy_") or item_id.begins_with("furn_ladybug_") or item_id in ["furn_gift_pile", "toy_winter_music_box"]:
		_add_m7_cyl(root, Vector3(0.0, 0.18, 0.0), 0.24, 0.22, 0.32, main_c)
		_add_m7_cyl(root, Vector3(0.0, 0.36, 0.0), 0.26, 0.26, 0.05, Color("#FAF4E6"))
		_add_m7_petal_box(root, Vector3(0.0, 0.42, 0.0), Vector3(0.18, 0.08, 0.18), Color("#F8D466"))
		return true
	return false


static func _build_ecology_item(root: Node3D, item_id: String, catalog: ValleyCatalog = null) -> void:
	match item_id:
		"ing_fresh_fish_fillet":
			# Cedar prep board + two glistening coral-salmon fish fillets + lemon wedge & herb leaf
			_add_m7_petal_box(root, Vector3(0.0, 0.028, 0.0), Vector3(0.50, 0.048, 0.34), Color("#B88454"))
			_add_m7_petal_box(root, Vector3(0.28, 0.028, 0.0), Vector3(0.10, 0.044, 0.12), Color("#A47244"))
			_add_m7_petal_box(root, Vector3(-0.07, 0.082, 0.04), Vector3(0.24, 0.052, 0.11), Color("#E8927A"), Vector3(0.0, 12.0, 0.0))
			_add_m7_petal_box(root, Vector3(-0.07, 0.108, 0.04), Vector3(0.22, 0.012, 0.095), Color("#F6C2B0"), Vector3(0.0, 12.0, 0.0))
			_add_m7_petal_box(root, Vector3(0.06, 0.082, -0.06), Vector3(0.22, 0.048, 0.10), Color("#E48870"), Vector3(0.0, -8.0, 0.0))
			_add_m7_cyl(root, Vector3(0.15, 0.072, 0.09), 0.055, 0.055, 0.02, Color("#F6D458"), Vector3(0.0, 0.0, 12.0), 10)
			_add_m7_petal_box(root, Vector3(-0.18, 0.074, -0.08), Vector3(0.08, 0.024, 0.06), Color("#62A858"), Vector3(0.0, 22.0, 0.0))
		"ing_fresh_seafood_meat":
			# Porcelain chill bowl with crushed ice + coral shrimp & pearl scallop meat
			_add_m7_cyl(root, Vector3(0.0, 0.085, 0.0), 0.24, 0.17, 0.15, Color("#EEF2F4"), Vector3.ZERO, 14)
			_add_m7_cyl(root, Vector3(0.0, 0.152, 0.0), 0.21, 0.21, 0.025, Color("#CFEAF4"), Vector3.ZERO, 12)
			_add_m7_sphere_scaled(root, Vector3(-0.07, 0.19, 0.03), 0.078, Vector3(1.22, 0.65, 0.85), Color("#EE8B76"), Vector3(0.0, 24.0, 0.0))
			_add_m7_sphere_scaled(root, Vector3(0.07, 0.19, -0.02), 0.066, Vector3(1.05, 0.72, 1.05), Color("#FAF4E8"))
			_add_m7_sphere_scaled(root, Vector3(0.01, 0.20, 0.08), 0.058, Vector3(1.15, 0.60, 0.82), Color("#F2A088"), Vector3(0.0, -30.0, 0.0))
		"spoiled_food":
			# Tied olive-taupe compost pouch with wilted leaf (cozy & unmistakable, zero pure black)
			_add_m7_sphere_scaled(root, Vector3(0.0, 0.14, 0.0), 0.19, Vector3(1.12, 0.88, 1.04), Color("#8B8468"))
			_add_m7_cyl(root, Vector3(0.0, 0.28, 0.0), 0.09, 0.055, 0.10, Color("#7A735A"), Vector3.ZERO, 10)
			_add_m7_cyl(root, Vector3(0.0, 0.25, 0.0), 0.078, 0.078, 0.026, Color("#B49664"), Vector3.ZERO, 10)
			_add_m7_petal_box(root, Vector3(0.08, 0.29, 0.04), Vector3(0.11, 0.026, 0.06), Color("#989660"), Vector3(18.0, 12.0, -32.0))
		"compost_mulch":
			# Burlap organic mulch sack with rich earth & bright green sprout emblem
			_add_m7_petal_box(root, Vector3(0.0, 0.19, 0.0), Vector3(0.32, 0.36, 0.20), Color("#B8986E"))
			_add_m7_petal_box(root, Vector3(0.0, 0.37, 0.0), Vector3(0.28, 0.05, 0.16), Color("#624834"))
			_add_m7_petal_box(root, Vector3(0.0, 0.20, 0.105), Vector3(0.18, 0.14, 0.02), Color("#FAF2DF"))
			_add_m7_petal_box(root, Vector3(-0.03, 0.21, 0.12), Vector3(0.06, 0.035, 0.018), Color("#62A858"), Vector3(0.0, 0.0, 26.0))
			_add_m7_petal_box(root, Vector3(0.03, 0.21, 0.12), Vector3(0.06, 0.035, 0.018), Color("#62A858"), Vector3(0.0, 0.0, -26.0))
		"furn_retro_fridge":
			# Rounded retro cream refrigerator with distinct door seam, brushed steel handles, mint nameplate & cool LED
			_add_m7_petal_box(root, Vector3(0.0, 0.05, 0.0), Vector3(0.76, 0.10, 0.66), Color("#6E685E"))
			_add_m7_petal_box(root, Vector3(0.0, 0.90, 0.0), Vector3(0.84, 1.62, 0.72), Color("#E6DEC8"))
			_add_m7_petal_box(root, Vector3(0.0, 1.72, 0.0), Vector3(0.80, 0.06, 0.68), Color("#F4EFE0"))
			# Upper freezer door & lower chill door panels + crisp warm-taupe divider groove
			_add_m7_petal_box(root, Vector3(0.0, 1.44, 0.368), Vector3(0.76, 0.44, 0.045), Color("#F6F1E2"))
			_add_m7_petal_box(root, Vector3(0.0, 0.66, 0.368), Vector3(0.76, 1.00, 0.045), Color("#F6F1E2"))
			_add_m7_petal_box(root, Vector3(0.0, 1.19, 0.378), Vector3(0.82, 0.045, 0.04), Color("#9E9480"))
			# Contrasting brushed steel handles + mint retro emblem + cool aqua indicator LED
			_add_m7_petal_box(root, Vector3(-0.27, 1.40, 0.415), Vector3(0.055, 0.24, 0.055), Color("#6A747A"))
			_add_m7_petal_box(root, Vector3(-0.27, 0.94, 0.415), Vector3(0.055, 0.36, 0.055), Color("#6A747A"))
			_add_m7_petal_box(root, Vector3(-0.26, 1.40, 0.438), Vector3(0.032, 0.22, 0.02), Color("#C6D0D4"))
			_add_m7_petal_box(root, Vector3(-0.26, 0.94, 0.438), Vector3(0.032, 0.34, 0.02), Color("#C6D0D4"))
			_add_m7_petal_box(root, Vector3(0.02, 1.54, 0.398), Vector3(0.26, 0.055, 0.025), Color("#5E9E8A"))
			_add_m7_sphere_scaled(root, Vector3(0.28, 1.54, 0.402), 0.032, Vector3.ONE, Color("#92E8FA"), Vector3.ZERO, Color("#74D8EE"), 0.65)
		"furn_garden_planter_box", "furn_terracotta_flowerpot":
			IslePlant3DScript.build_botanical_furniture(root, item_id, catalog)
