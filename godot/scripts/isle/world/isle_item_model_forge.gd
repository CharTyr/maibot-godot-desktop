extends RefCounted
class_name IsleItemModelForge
## Unified procedural 3D item model factory for MaiValley ACNH.
## Builds unmistakable, sculpted 3D low-poly models for EVERY item ID (fruits, gatherables,
## minerals, 6 distinct seashells, Bell bags, camping gear, 8 distinct tools, furniture, critters).
## Shared identically by BOTH IsleWorldProps (live 3D world) AND IsleItemThumbBaker (real 3D pocket icons!).

const Closet = preload("res://scripts/isle/player/isle_closet.gd")
const IsleContentDBScript = preload("res://scripts/isle/core/isle_content_db.gd")
const IsleCritter3DSculptScript = preload("res://scripts/isle/world/isle_critter_3d_sculpt.gd")
const IslePlant3DScript = preload("res://scripts/isle/world/isle_plant_3d.gd")
const IsleVoxelToolForgeScript = preload("res://scripts/isle/world/isle_voxel_tool_forge.gd")
const PropForgeScript = preload("res://scripts/valley_prop_forge.gd")
const CritterSpriteForgeScript = preload("res://scripts/isle/world/isle_critter_sprite_forge.gd")
const Bug3DScript = preload("res://scripts/isle/world/isle_critter_bug_3d.gd")
const Sea3DScript = preload("res://scripts/isle/world/isle_critter_sea_3d.gd")
const SeasonalForgeScript = preload("res://scripts/isle/world/isle_seasonal_model_forge.gd")
const ProceduralCookingScript = preload("res://scripts/isle/activities/isle_procedural_cooking.gd")

static var _procedural_mesh_cache: Dictionary = {}
static var _steam_mat: ShaderMaterial = null
static var _steam_quad: QuadMesh = null
static var _song_cover_mat_cache: Dictionary = {}
static var _song_cover_quad: QuadMesh = null
static var _bare_skin_img: Image = null
static var _blank_face_img: Image = null
const MAX_PROCEDURAL_CACHE := 256


static func clear_cache() -> void:
	_procedural_mesh_cache.clear()
	_song_cover_mat_cache.clear()
	_steam_mat = null
	_steam_quad = null
	_song_cover_quad = null
	_bare_skin_img = null
	_blank_face_img = null
	SeasonalForgeScript.clear_cache()


const CAFE_HANDHELD_CUP_IDS: PackedStringArray = [
	"cafe_takeout_coffee",
	"cafe_takeout_tide",
	"cafe_takeout_oat",
	"cafe_takeout_citrus",
	"cafe_takeout_mocha",
	"cafe_blend_tide",
	"cafe_oat_latte",
	"cafe_citrus_brew",
	"cafe_cane_mocha",
]


static func is_cafe_cup_prop(prop_id: String) -> bool:
	return CAFE_HANDHELD_CUP_IDS.has(prop_id.strip_edges())


static func resolve_handheld_prop_id_for_slot(slot: Dictionary, db: IsleContentDBScript = null) -> String:
	if slot.is_empty():
		return ""
	var iid := String(slot.get("id", "")).strip_edges()
	if iid == "cafe_takeout_coffee":
		var raw_meta: Variant = slot.get("meta", {})
		var brew_id := String((raw_meta as Dictionary).get("brew_id", "")).strip_edges() if (raw_meta is Dictionary) else ""
		match brew_id:
			"cafe_oat_latte": return "cafe_takeout_oat"
			"cafe_citrus_brew": return "cafe_takeout_citrus"
			"cafe_cane_mocha": return "cafe_takeout_mocha"
			_: return "cafe_takeout_tide"
	return resolve_handheld_prop_id(iid, db)


static func resolve_handheld_prop_id(item_id: String, db: IsleContentDBScript = null) -> String:
	if item_id == "cafe_takeout_coffee":
		return "cafe_takeout_tide"
	if CAFE_HANDHELD_CUP_IDS.has(item_id):
		return item_id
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
		"tool_vault_pole": return "vault_pole"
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
	"dish_seafood_chowder",
	"dish_pan_seared_fillet",
	"dish_kelp_dashi",
	"dish_lake_lotus_stew",
	"dish_chanterelle_risotto",
	"dish_pumpkin_gnocchi",
	"dish_rose_floral_tea",
	"dish_mum_herbal_tea",
	"dish_hyacinth_bloom_tea",
	"dish_valley_surf_turf_pie",
	"furn_harvest_casserole",
	"furn_nye_noodles",
	"furn_spring_dumpling_platter",
]

const HABITAT_CRITTER_BOUNDS := {
	"furn_aquarium_tabletop": AABB(Vector3(-0.35, 0.14, -0.14), Vector3(0.70, 0.25, 0.28)),
	"furn_aquarium_panorama": AABB(Vector3(-0.76, 0.68, -0.28), Vector3(1.52, 0.48, 0.56)),
	"furn_terrarium_dome": AABB(Vector3(-0.26, 0.16, -0.26), Vector3(0.52, 0.40, 0.52)),
	"furn_terrarium_conservatory": AABB(Vector3(-0.74, 0.62, -0.28), Vector3(1.48, 0.56, 0.56)),
	"furn_outdoor_koi_basin": AABB(Vector3(-0.58, 0.18, -0.58), Vector3(1.16, 0.18, 1.16)),
	"furn_fish_cooler": AABB(Vector3(-0.28, 0.12, -0.16), Vector3(0.56, 0.22, 0.32)),
	"furn_artisanal_bug_cage": AABB(Vector3(-0.22, 0.14, -0.20), Vector3(0.44, 0.32, 0.40)),
}

const GALLERY_PLINTH_EXHIBIT_OFFSET := Vector3(0.0, 0.86, 0.0)


static func get_habitat_critter_bounds(target: Variant) -> AABB:
	## Returns the interior local AABB for spawning swimming 2D fish or 3D critters inside a habitat.
	## Accepts either a built habitat Node3D (checking CritterBounds) or a habitat item_id String.
	if target is Node3D:
		var n3 := target as Node3D
		if n3.has_meta("critter_bounds_aabb"):
			return n3.get_meta("critter_bounds_aabb") as AABB
		var cb := n3.get_node_or_null("CritterBounds") as Node3D
		if cb != null and cb.has_meta("bounds_aabb"):
			return cb.get_meta("bounds_aabb") as AABB
		var hid := String(n3.get_meta("habitat_item_id", ""))
		if HABITAT_CRITTER_BOUNDS.has(hid):
			return HABITAT_CRITTER_BOUNDS[hid] as AABB
	elif target is String:
		var sid := String(target)
		if HABITAT_CRITTER_BOUNDS.has(sid):
			return HABITAT_CRITTER_BOUNDS[sid] as AABB
	return AABB(Vector3(-0.24, 0.14, -0.14), Vector3(0.48, 0.24, 0.28))


static func get_exhibit_anchor_offset(target: Variant) -> Vector3:
	## Returns the local mount point at the top surface of a gallery plinth (or ExhibitAnchor child).
	if target is Node3D:
		var n3 := target as Node3D
		var ea := n3.get_node_or_null("ExhibitAnchor") as Node3D
		if ea != null:
			return ea.position
		if n3.has_meta("exhibit_surface_y"):
			return Vector3(0.0, float(n3.get_meta("exhibit_surface_y", GALLERY_PLINTH_EXHIBIT_OFFSET.y)), 0.0)
	return GALLERY_PLINTH_EXHIBIT_OFFSET

const CURATED_CATALOG_UPGRADES := {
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
	extra_remap: Dictionary = {},
	spawn_lights: bool = true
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
			inst.set_meta("_mv_glass_mode", glass_mode)
			inst.set_meta("_mv_remap", remap.duplicate(true))
			if spawn_lights:
				# P2-04: Instantiate validated declarative_lights / lights metadata into live OmniLight3D nodes!
				var l_arr: Array = pkg.get("lights", []) as Array
				if l_arr.is_empty():
					l_arr = blk.get("declarative_lights", blk.get("lights", [])) as Array
				var has_existing_light := not inst.find_children("*", "OmniLight3D", true, false).is_empty()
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
			else:
				for lch in inst.find_children("*", "OmniLight3D", true, false):
					if lch is Node:
						var p_l := (lch as Node).get_parent()
						if p_l != null:
							p_l.remove_child(lch as Node)
						(lch as Node).free()
	elif catalog.has_method("is_palette_mesh") and catalog.is_palette_mesh(bid):
		var pm: Mesh = catalog.get_palette_array_mesh(bid)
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
		IsleCritter3DSculptScript.bind_catalog_materials(catalog, inst, glass_mode, remap)
		inst.set_meta("_mv_glass_mode", glass_mode)
		inst.set_meta("_mv_remap", remap.duplicate(true))
		if not spawn_lights:
			for lch2 in inst.find_children("*", "OmniLight3D", true, false):
				if lch2 is Node:
					var p_l2 := (lch2 as Node).get_parent()
					if p_l2 != null:
						p_l2.remove_child(lch2 as Node)
					(lch2 as Node).free()
	return inst


static func _try_build_curated_catalog_upgrade(
	root: Node3D,
	item_id: String,
	catalog: ValleyCatalog,
	variant_override: String,
	spawn_lights: bool = true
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
		SeasonalForgeScript.merge_static_primitives(root, "MergedRodStand", false)
		if catalog.has_block("prop_fish_creel"):
			var creel := instantiate_catalog_block(catalog, "prop_fish_creel", "default", {}, spawn_lights)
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
		SeasonalForgeScript.merge_static_primitives(root, "MergedDryRack", false)
		var hang_ids: Array[String] = ["fish_silverline_pike", "fish_sunny_crucian", "fish_amber_koi"]
		for hi in range(3):
			var fb: String = hang_ids[hi]
			if not catalog.has_block(fb):
				continue
			var fnode := instantiate_catalog_block(catalog, fb, "default", {}, spawn_lights)
			if fnode != null:
				fnode.position = Vector3(-0.28 + float(hi) * 0.28, 0.72, 0.0)
				fnode.rotation_degrees = Vector3(0.0, 12.0 * float(hi - 1), -86.0)
				fnode.scale = Vector3.ONE * 0.68
				root.add_child(fnode)
		return true

	if item_id == "furn_outdoor_picnic_set" and catalog.has_block("prop_picnic_basket") and catalog.has_block("in_rug_sage_large"):
		var mat_rug := instantiate_catalog_block(catalog, "in_rug_sage_large", "coral_warm", {"fabric_sage": "fabric_coral"}, spawn_lights)
		if mat_rug != null:
			mat_rug.scale = Vector3(0.66, 1.0, 0.66)
			root.add_child(mat_rug)
		var bsk := instantiate_catalog_block(catalog, "prop_picnic_basket", variant_override, {}, spawn_lights)
		if bsk != null:
			bsk.position = Vector3(-0.34, 0.03, -0.18)
			root.add_child(bsk)
		if catalog.has_block("prop_teapot_cups"):
			var tea := instantiate_catalog_block(catalog, "prop_teapot_cups", "default", {}, spawn_lights)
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
	var inst := instantiate_catalog_block(catalog, bid, use_var, extra_remap, spawn_lights)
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


static func _instantiate_cached_procedural(root: Node3D, entry: Dictionary) -> void:
	var parts: Array = entry.get("parts", []) as Array
	for pv in parts:
		var pd := pv as Dictionary
		var mi := MeshInstance3D.new()
		mi.name = String(pd.get("name", "ProcPart"))
		mi.mesh = pd.get("mesh", null) as Mesh
		mi.material_override = pd.get("mat", null) as Material
		mi.transform = pd.get("xf", Transform3D.IDENTITY) as Transform3D
		if bool(pd.get("no_shadow", false)):
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(mi)
	if bool(entry.get("emissive_glow", false)):
		root.set_meta("emissive_glow", true)


static func _capture_static_procedural_to_cache(cache_key: String, root: Node3D) -> void:
	SeasonalForgeScript.merge_static_primitives(root, "MergedProc", true)
	# Only cache pure-static MeshInstance3D trees (no nested lights, pivots, or sub-Node3D hierarchies).
	var parts: Array[Dictionary] = []
	for ch in root.get_children():
		if not (ch is MeshInstance3D):
			return
		var mi := ch as MeshInstance3D
		if mi.mesh == null or mi.get_child_count() > 0:
			return
		parts.append({
			"name": String(mi.name),
			"mesh": mi.mesh,
			"mat": mi.material_override,
			"xf": mi.transform,
			"no_shadow": mi.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF,
		})
	if parts.is_empty():
		return
	if _procedural_mesh_cache.size() >= MAX_PROCEDURAL_CACHE:
		_procedural_mesh_cache.erase(_procedural_mesh_cache.keys()[0])
	_procedural_mesh_cache[cache_key] = {
		"parts": parts,
		"emissive_glow": root.has_meta("emissive_glow"),
	}


const Landscape = preload("res://scripts/isle/world/isle_landscape.gd")

static func build_item_model(item_id: String, db: IsleContentDBScript, catalog: ValleyCatalog = null, variant_override: String = "", item_meta: Dictionary = {}, spawn_lights: bool = true) -> Node3D:
	if db != null and (db.item_has_tag(item_id, "landscape") or db.get_item_category(item_id) == "fence" or item_id.begins_with("shrub_")):
		var landscape := Landscape.new()
		if item_id.begins_with("fence_"):
			landscape.fence(item_id, 10, "summer", "auto", false)
		elif item_id.begins_with("shrub_"):
			landscape.shrub(item_id, "spring", true)
		else:
			landscape.build(item_id)
		return landscape
	var root := Node3D.new()
	root.name = "Model_%s" % item_id
	if catalog != null:
		IsleCritter3DSculptScript.register_catalog(catalog)
	var idef: Dictionary = db.get_item(item_id) if db != null else {}

	# 0. Character-adjacent assets (ALL critters: fish/bugs/sea, ALL handheld tools & festival hand props,
	#    and ALL character wearables/hats/clothing/wetsuits) render as crisp 2D always-camera-facing pixel art!
	if CritterSpriteForgeScript.is_2d_character_asset(item_id, db):
		var hpid := resolve_handheld_prop_id(item_id, db)
		if not hpid.is_empty() and CritterSpriteForgeScript.is_2d_handheld_prop(hpid):
			var paint_r := tool_paint_ramp_for_variant(variant_override)
			var p2d = CritterSpriteForgeScript.build_2d_handheld_node(hpid, paint_r, 1)
			if p2d != null:
				root.add_child(p2d)
				root.set_meta("critter_2d_billboard", true)
				if p2d.has_meta("emissive_glow"):
					root.set_meta("emissive_glow", true)
				return root
		var bn2d = CritterSpriteForgeScript.build_world_billboard_node(item_id, db, variant_override, item_meta, 1.12)
		root.add_child(bn2d)
		root.set_meta("critter_2d_billboard", true)
		return root

	# 0.2 True 3D Voxel Tools & Festival Handhelds (matching VoxelActorRig 1:1 voxel grain!)
	var vox_hpid := resolve_handheld_prop_id(item_id, db)
	if not vox_hpid.is_empty() and IsleVoxelToolForgeScript.has_voxel_tool(vox_hpid):
		var paint_r := tool_paint_ramp_for_variant(variant_override)
		var vtool := IsleVoxelToolForgeScript.build_voxel_tool(vox_hpid, paint_r, 1, spawn_lights, true)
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
	if item_id == "farm_frame":
		_build_keepsake_frame(root, "furn_keepsake_photo_frame")
		return root
	if item_id.begins_with("farm_") or item_id.begins_with("dish_farm_"):
		root.add_child(preload("res://scripts/isle/pasture/sculpt.gd").new().prop(catalog, item_id))
		return root
	if cat_s == "bug" or item_id.begins_with("bug_"):
		var bdef := db.get_bug(item_id) if db != null else {}
		var b3d = Bug3DScript.build_bug_node(item_id, bdef, catalog, true, spawn_lights)
		root.add_child(b3d)
		root.set_meta("critter_3d", true)
		root.set_meta("live_bug_3d", b3d)
		return root
	if cat_s == "sea" or item_id.begins_with("sea_"):
		var sdef := db.get_sea_creature(item_id) if db != null else {}
		var s3d = Sea3DScript.build_sea_node(item_id, sdef, catalog, true, spawn_lights)
		root.add_child(s3d)
		root.set_meta("critter_3d", true)
		root.set_meta("live_sea_3d", s3d)
		return root

	# 1. Legacy non-2D handheld props (if any) route through ValleyPropForge.
	if item_id.begins_with("tool_") and item_id != "tool_star_wand" and catalog != null:
		var hpid := resolve_handheld_prop_id(item_id, db)
		if not hpid.is_empty():
			var paint_r := tool_paint_ramp_for_variant(variant_override)
			var prop_n = PropForgeScript.build_handheld_prop_node(catalog, hpid, "fabric_coral", 1, paint_r)
			if prop_n != null:
				prop_n.scale = Vector3.ONE
				root.add_child(prop_n)
				return root

	# 1.8 Bespoke sculpted overrides that take priority over legacy generic block_id mappings
	if item_id == "rug_clover_round" and SeasonalForgeScript.try_build_item(root, item_id):
		return root
	if item_id in ["furn_keepsake_photo_frame", "furn_keepsake_wall_frame"]:
		_build_keepsake_frame(root, item_id)
		return root
	if item_id in ["furn_aquarium_tabletop", "furn_aquarium_panorama", "furn_terrarium_dome", "furn_terrarium_conservatory", "furn_outdoor_koi_basin"]:
		_build_habitat_enclosure(root, item_id, item_meta)
		return root
	if item_id == "furn_gallery_plinth":
		_build_gallery_plinth(root)
		return root

	# 2. REAL handcrafted palette-ramped .glb / UGC assets from block_catalog.json FIRST!
	if catalog != null and not idef.is_empty():
		var bid := String(idef.get("block_id", "")).strip_edges()
		if not bid.is_empty() and catalog.has_block(bid):
			var use_var := variant_override.strip_edges()
			if use_var.is_empty():
				use_var = String(idef.get("default_variant", "default")).strip_edges()
			if item_id == "rug_garden_botanical" and (use_var.is_empty() or use_var == "default"):
				use_var = "lavender"
			var inst := instantiate_catalog_block(catalog, bid, use_var, {}, spawn_lights)
			if inst != null:
				if item_id == "furn_hydrangea_bush":
					inst.scale = Vector3.ONE * 0.86
				root.add_child(inst)
				if HOT_STEAM_DISH_IDS.has(item_id):
					_attach_coffee_steam_quads(root, Vector3(0.0, 0.34, 0.0), 0.88)
				return root

	# 2.5 Curated .glb & 31 builtin_ugc_blueprints upgrades for rugs, cooked dishes, seasonal & heritage furniture!
	if catalog != null and _try_build_curated_catalog_upgrade(root, item_id, catalog, variant_override, spawn_lights):
		return root

	# 2.8 IslePlant3D & catalog-sensitive procedural builders (already cached internally as indexed ArrayMeshes)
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
		"forage_pine_mushroom", "forage_chanterelle", "forage_moss_cap", "forage_pinecone", "forage_acorn", "forage_river_pebble", "forage_driftwood", "forage_wild_berry":
			_build_lake_forage(root, item_id, catalog)
			return root
		"flower_lily_of_valley":
			_build_lily_of_valley(root, false, catalog)
			return root
		"seed_rose_red", "seed_tulip_yellow", "seed_cosmos_white", "sapling_hardwood", "sapling_cedar", "potted_tree":
			_build_seed_or_sapling(root, item_id, item_meta, catalog)
			return root
		"furn_potted_plant":
			_build_potted_plant(root, catalog)
			return root
		"furn_coffee_plant":
			IslePlant3DScript.build_botanical_furniture(root, "furn_coffee_plant", catalog)
			return root
		"furn_garden_planter_box", "furn_terracotta_flowerpot":
			IslePlant3DScript.build_botanical_furniture(root, item_id, catalog)
			return root
		"furn_cherry_blossom_bonsai", "furn_cherry_blossom_branches", "furn_cherry_blossom_pond_stone", "furn_harvest_wheat_decor":
			if IslePlant3DScript.build_botanical_furniture(root, item_id, catalog):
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
	if item_id.begins_with("music_song_"):
		_build_music_record(root, item_id, db)
		return root
	if item_id.begins_with("model_"):
		_build_specimen_trophy(root, item_id, idef, db, catalog)
		return root
	if item_id.begins_with("gyroid_") and item_id != "gyroid_fragment":
		_build_gyroid_sculpture(root, item_id, variant_override)
		return root
	if SeasonalForgeScript.try_build_item(root, item_id):
		if HOT_STEAM_DISH_IDS.has(item_id):
			_attach_coffee_steam_quads(root, Vector3(0.0, 0.36, 0.0), 0.85)
		return root
	if item_id == "furn_cafe_pendant_trio":
		_build_cafe_item_or_prop(root, item_id, catalog, spawn_lights)
		return root

	# 2.9 Static (item_id, variant) cache for all pure-static procedural builders!
	var eff_proc_var := variant_override.strip_edges()
	if item_id == "dish_custom" and eff_proc_var.is_empty():
		eff_proc_var = String(item_meta.get("cook_dna", "")).strip_edges()
	var has_cat_tag := 1 if (catalog != null and item_id in ["customization_kit", "furn_ceramic_vase", "furn_mushroom_lamp", "furn_moss_stepping_stones"]) else 0
	var pcache_key := "%s|%s|%d" % [item_id, eff_proc_var.to_lower(), has_cat_tag]
	if _procedural_mesh_cache.has(pcache_key):
		_instantiate_cached_procedural(root, _procedural_mesh_cache[pcache_key] as Dictionary)
		return root

	# 3. Sculpted procedural 3D models ONLY for items without a dedicated block_catalog .glb!
	var built_proc := true
	match item_id:
		"wood_soft", "wood_normal", "wood_hard":
			_build_wood_bundle(root, item_id)
		"stone", "clay", "iron_nugget", "gold_nugget":
			_build_mineral(root, item_id)
		"wasp_nest":
			_build_wasp_nest(root)
		"medicine":
			_build_medicine_bag(root)
		"shell_sand_dollar", "shell_coral", "shell_venus_comb", "shell_conch", "shell_cowrie", "shell_giant_clam":
			_build_shell(root, item_id)
		"bells_bag_1000", "bells_bag_10000", "bells_bag_99000":
			_build_bells_bag(root, item_id)
		"camp_tent_kit":
			_build_tent_kit(root)
		"partner_cabin_kit":
			_build_partner_cabin_kit(root)
		"camp_cot":
			_build_camp_cot(root)
		"camp_lantern":
			_build_camp_lantern(root)
		"camp_radio":
			_build_camp_radio(root)
		"manila_clam":
			_build_manila_clam(root)
		"fish_bait":
			_build_fish_bait(root)
		"diy_recipe_card":
			_build_diy_recipe_card(root)
		"furn_campfire":
			_build_campfire(root)
		"furn_diy_workbench":
			_build_diy_workbench(root)
		"furn_nook_terminal":
			_build_nook_terminal(root)
		"furn_bulletin_board":
			_build_bulletin_board(root)
		"furn_island_flagpole":
			_build_island_flagpole_thumb(root)
		"furn_stone_stool":
			_build_stone_piece(root, false)
		"furn_stone_table":
			if variant_override.strip_edges().to_lower() == "walnut_communal":
				_build_walnut_communal_table(root)
			else:
				_build_stone_piece(root, true)
		"furn_hay_bed":
			_build_hay_bed(root)
		"furn_brick_oven":
			_build_brick_oven(root)
		"fence_simple_wood":
			_build_fence(root, false)
		"fence_stone":
			_build_fence(root, true)
		"customization_kit":
			_build_custom_kit(root, catalog)
		"nook_miles_ticket", "bell_voucher":
			_build_ticket(root, item_id == "bell_voucher")
		"wrapping_paper":
			_build_wrapping_paper(root)
		"tailor_kit":
			_build_tailor_kit(root)
		"natural_pearl":
			_build_pearl(root)
		"star_fragment":
			_build_star_fragment(root, "normal")
		"large_star_fragment":
			_build_star_fragment(root, "large")
		"zodiac_star_fragment":
			_build_star_fragment(root, "zodiac")
		"hha_pennant", "hha_plaque_bronze", "hha_plaque_silver", "hha_plaque_gold", "hha_trophy_bronze", "hha_trophy_silver", "hha_trophy_gold":
			_build_hha_award(root, item_id)
		"communicator_part", "rusty_part":
			_build_comm_part(root, item_id == "rusty_part")
		"furn_crescent_chair", "furn_nova_light", "furn_starry_garland":
			_build_starlight_furniture(root, item_id)
		"furn_mermaid_bed", "furn_mermaid_vanity", "furn_mermaid_shelf":
			_build_mermaid_furniture(root, item_id)
		"furn_nautical_compass", "furn_harbor_lighthouse", "furn_ship_bottle":
			_build_nautical_furniture(root, item_id)
		"furn_mushroom_lamp", "furn_pinecone_lantern", "furn_moss_stepping_stones", "furn_driftwood_bench", "furn_lakeside_creel", "furn_firewood_rack":
			_build_lake_furniture(root, item_id, catalog)
		"furn_lake_creel":
			_build_lake_creel(root)
		"tour_snorkel_rack":
			_build_tour_snorkel_rack(root)
		"ing_fresh_fish_fillet", "ing_fresh_seafood_meat", "spoiled_food", "compost_mulch", "furn_retro_fridge":
			_build_ecology_item(root, item_id, catalog)
		"furn_tailor_sewing_table", "furn_tailor_garment_rack", "furn_tailor_fitting_curtain", "furn_tailor_sewing", "furn_tailor_rack", "furn_tailor_mannequin", "furn_tailor_booth":
			_build_tailor_prop(root, item_id)
		"furn_kitchen_stove":
			_build_kitchen_stove(root)
		"furn_plush_sofa":
			_build_sofa(root)
		"furn_wardrobe":
			_build_wardrobe(root)
		"furn_record_player":
			_build_record_player(root)
		"furn_rug_woven":
			_build_rug(root)
		"furn_wall_clock":
			_build_wall_clock(root)
		"furn_ceramic_vase":
			_build_vase(root, catalog)
		"furn_dining_table":
			_build_table_or_basket(root, false)
		"gyroid_fragment":
			_build_gyroid_fragment(root)
		"furn_wooden_chair", "furn_camp_stool":
			_build_chair(root, Color("#C6945A") if item_id == "furn_wooden_chair" else Color("#D8BF92"))
		"furn_wooden_table", "furn_picnic_basket":
			_build_table_or_basket(root, item_id == "furn_picnic_basket")
		"furn_desk_lamp":
			_build_camp_lantern(root)
		"furn_tea_set":
			_build_tea_set(root)
		"furn_bookshelf":
			_build_bookshelf(root)
		_:
			built_proc = false

	if not built_proc:
		if item_id.begins_with("food_"):
			_build_food_prep_bag(root, item_id)
		elif _try_build_m8_seasonal_item(root, item_id, idef, catalog):
			pass
		elif item_id.begins_with("rug_"):
			_build_rug(root)
		elif item_id == "dish_custom" or eff_proc_var.begins_with("pc1|"):
			_build_procedural_custom_dish(root, eff_proc_var, db)
		elif item_id.begins_with("dish_"):
			_build_cooked_dish(root, item_id)
		elif item_id.begins_with("cafe_") or item_id in ["furn_coffee_beans", "furn_bone_china_cup", "furn_siphon_brewer", "furn_cafe_curved_counter", "furn_cafe_siphon_rig", "furn_cafe_vintage_grinder", "furn_cafe_barstool", "furn_cafe_back_shelf", "furn_cafe_pendant_trio"]:
			_build_cafe_item_or_prop(root, item_id, catalog, spawn_lights, variant_override)
		else:
			var col_s := String(idef.get("color", "#D4A876")) if not idef.is_empty() else "#D4A876"
			var col := Color.html(col_s) if Color.html_is_valid(col_s) else Color("#D4A876")
			_add_box(root, Vector3(0.0, 0.25, 0.0), Vector3(0.50, 0.50, 0.50), col)

	if item_id == "furn_harvest_hearth":
		SeasonalForgeScript.merge_static_primitives(root, "MergedHearth", false)
		var hf := root.get_node_or_null("HearthFlame") as Node3D
		if hf != null:
			SeasonalForgeScript.merge_static_primitives(hf, "MergedHearthFlame", false)
		return root

	_capture_static_procedural_to_cache(pcache_key, root)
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


static func _build_partner_cabin_kit(root: Node3D) -> void:
	## Distinct jade-teal Partner Cabin site-kit crate with terracotta gable roof emblem & awning stripes
	## so it is unmistakable from the yellow `camp_tent_kit` suitcase even at 32x32 pocket thumb size!
	_add_box(root, Vector3(0.0, 0.23, 0.0), Vector3(0.68, 0.40, 0.46), Color("#589E84"))
	# Warm cedar corner trim & base rail
	_add_box(root, Vector3(0.0, 0.04, 0.0), Vector3(0.72, 0.08, 0.50), Color("#7C5338"))
	_add_box(root, Vector3(-0.20, 0.23, 0.0), Vector3(0.07, 0.42, 0.49), Color("#3D7466"))
	_add_box(root, Vector3(0.20, 0.23, 0.0), Vector3(0.07, 0.42, 0.49), Color("#3D7466"))
	# Miniature pitched terracotta storefront roof lid + cream awning badge on front
	_add_box(root, Vector3(-0.17, 0.49, 0.0), Vector3(0.42, 0.09, 0.50), Color("#D26D4C"), Vector3(0.0, 0.0, 0.42))
	_add_box(root, Vector3(0.17, 0.49, 0.0), Vector3(0.42, 0.09, 0.50), Color("#D26D4C"), Vector3(0.0, 0.0, -0.42))
	_add_box(root, Vector3(0.0, 0.56, 0.0), Vector3(0.14, 0.08, 0.52), Color("#B8583B"))
	_add_box(root, Vector3(0.0, 0.26, 0.24), Vector3(0.26, 0.18, 0.04), Color("#FAF2DF"))
	_add_box(root, Vector3(0.0, 0.34, 0.25), Vector3(0.28, 0.06, 0.05), Color("#D26D4C"))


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
	var plinth := Node3D.new()
	plinth.name = "RetailPlinth"
	_add_box(plinth, Vector3(0, 0.12, 0), Vector3(width, 0.24, depth), Color("#875238"))
	_add_box(plinth, Vector3(0, 0.245, 0), Vector3(width + 0.05, 0.07, depth + 0.05), Color("#F7D595"))
	_add_box(plinth, Vector3(0, 0.29, 0), Vector3(width - 0.12, 0.04, depth - 0.12), fabric)
	# Price ticket and brass clip belong to the picked item and leave with it.
	var edge := depth * 0.5 + 0.08
	_add_box(plinth, Vector3(0, 0.24, edge), Vector3(0.88, 0.42, 0.1), Color("#843E33"))
	_add_box(plinth, Vector3(0, 0.24, edge + 0.06), Vector3(0.78, 0.32, 0.05), Color("#FFF1C6"))
	_add_box(plinth, Vector3(-0.25, 0.24, edge + 0.1), Vector3(0.16, 0.18, 0.03), Color("#D44838"))
	_add_box(plinth, Vector3(0.11, 0.24, edge + 0.1), Vector3(0.34, 0.07, 0.03), Color("#97654E"))
	SeasonalForgeScript.merge_static_primitives(plinth, "MergedPlinth", false)
	node.add_child(plinth)


static func dress_showroom(shell: Node3D, spec: Dictionary) -> void:
	var width := float(spec.width_m)
	var depth := float(spec.depth_m)
	var wall_z := -depth * 0.5 + 0.24
	var rid := String(spec.get("room_id", "main"))
	var ivory := Color("#FFEDC8")
	var wood := Color("#995F43")
	var decor := Node3D.new()
	decor.name = "ShowroomDecor_%s" % rid
	shell.add_child(decor)
	if rid == "upstairs":
		# Cozy private living area rug instead of retail canopy & signage.
		_add_box(decor, Vector3(-1.2, 0.018, 1.4), Vector3(6.6, 0.03, 4.0), Color("#D9A87E"))
		_add_box(decor, Vector3(-1.2, 0.028, 1.4), Vector3(5.9, 0.02, 3.3), Color("#F4E1C1"))
		SeasonalForgeScript.merge_static_primitives(decor, "ShowroomDecorMesh", false)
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
		_add_box(decor, Vector3(x, rail_y, wall_z + 0.38), Vector3(1.0, 0.14, 1.43), col, Vector3(0.34, 0, 0))
		_add_box(decor, Vector3(x, rail_y - 0.43, wall_z + 1.02), Vector3(1.0, 0.46, 0.14), col)
		_add_box(decor, Vector3(x, rail_y - 0.69, wall_z + 1.02), Vector3(0.77, 0.10, 0.14), col)
	_add_box(decor, Vector3(0, rail_y + 0.26, wall_z), Vector3(width, 0.16, 0.42), wood)
	if not main:
		_add_box(decor, Vector3(0, 0.016, 1.11), Vector3(width, 0.03, 2.30), tone)
		for z in [0.14, 2.08]:
			_add_box(decor, Vector3(0, 0.04, z), Vector3(width, 0.02, 0.086), Color("#F7CB80"))
		if rid == "clothes":
			# One unified boutique showcase carpet under the upper 5-mannequin runway + one calm fitting mat.
			_add_box(decor, Vector3(-0.5, 0.018, -3.2), Vector3(16.6, 0.024, 3.8), Color("#D8A49B"))
			_add_box(decor, Vector3(-0.5, 0.028, -3.2), Vector3(15.8, 0.02, 3.0), Color("#FAF0DA"))
			_add_box(decor, Vector3(9.8, 0.018, -5.8), Vector3(4.0, 0.024, 4.2), Color("#C9838B"))
			_add_box(decor, Vector3(9.8, 0.028, -5.8), Vector3(3.3, 0.02, 3.5), Color("#F8E9D0"))
			for x in [-7.8, 0.0, 7.8]:
				_add_cyl(decor, Vector3(x, 5.56, wall_z + 1.55), 0.04, 0.04, 1.05, wood)
				_add_cyl(decor, Vector3(x, 5.04, wall_z + 1.55), 0.46, 0.22, 0.36, Color("#EAB054"))
				_add_sphere(decor, Vector3(x, 4.86, wall_z + 1.55), 0.18, ivory)
		elif rid == "right":
			# Symmetrical long display mats framing the upper & front general store bays cleanly.
			_add_box(decor, Vector3(0.0, 0.018, -2.5), Vector3(21.6, 0.024, 3.2), Color("#92A578"))
			_add_box(decor, Vector3(0.0, 0.028, -2.5), Vector3(20.8, 0.02, 2.5), Color("#ECE3C8"))
			_add_box(decor, Vector3(0.0, 0.018, 5.6), Vector3(21.6, 0.024, 3.2), Color("#92A578"))
			_add_box(decor, Vector3(0.0, 0.028, 5.6), Vector3(20.8, 0.02, 2.5), Color("#ECE3C8"))
			for x in [-8.2, 0.0, 8.2]:
				_add_cyl(decor, Vector3(x, 5.56, wall_z + 1.55), 0.04, 0.04, 1.05, wood)
				_add_cyl(decor, Vector3(x, 5.04, wall_z + 1.55), 0.46, 0.22, 0.36, Color("#EAB054"))
				_add_sphere(decor, Vector3(x, 4.86, wall_z + 1.55), 0.18, ivory)
		SeasonalForgeScript.merge_static_primitives(decor, "ShowroomDecorMesh", false)
		return
	var runner := Color("#AD5441")
	var hx := width * 0.5
	var hz := depth * 0.5
	# Entry carpet leading straight from the south doorway to the front reception counter.
	var entry_len := maxf(4.8, hz - 0.6)
	var entry_cz := hz - entry_len * 0.5
	_add_box(decor, Vector3(0, 0.024, entry_cz), Vector3(3.10, 0.034, entry_len), runner)
	for x in [-1.35, 1.35]:
		_add_box(decor, Vector3(x, 0.052, entry_cz), Vector3(0.09, 0.02, entry_len - 0.2), ivory)
	# Branch carpets flush with every side wing entrance, staying clear of counter & corner lamps.
	var rsb := load("res://scripts/room_shell_builder.gd") as Script
	var spec_doors: Array = rsb.call("doors", spec) as Array
	for door in spec_doors:
		var d_target := String(door.get("target", ""))
		var foot: Vector3 = rsb.call("room_door_foot_for", spec, door) as Vector3
		var is_l := String(door.get("side", "")) == "left"
		var b_col := Color("#C2764B") if d_target == "left" else (Color("#B65769") if d_target == "clothes" else Color("#6D974B"))
		var b_len := (hx - 2.6) if d_target != "clothes" else (hx - 1.55)
		var b_cx := (-hx + b_len * 0.5) if is_l else (hx - b_len * 0.5)
		_add_box(decor, Vector3(b_cx, 0.016, foot.z), Vector3(b_len, 0.03, 1.95), b_col)
	for x in [-5.4, 0.0, 5.4]:
		_add_cyl(decor, Vector3(x, 5.42, wall_z + 1.55), 0.04, 0.04, 1.05, wood)
		_add_cyl(decor, Vector3(x, 4.90, wall_z + 1.55), 0.48, 0.23, 0.36, Color("#EAB054"))
		_add_sphere(decor, Vector3(x, 4.72, wall_z + 1.55), 0.19, ivory)
	# Wooden department signboards mounted above every wing entrance in the front lobby.
	for door in spec_doors:
		var d_target := String(door.get("target", ""))
		var sign_board := Node3D.new()
		decor.add_child(sign_board)
		sign_board.position = (rsb.call("room_door_center_for", spec, door) as Vector3) + Vector3(0, 3.44, 0.54)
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
	SeasonalForgeScript.merge_static_primitives(decor, "ShowroomDecorMesh", true)


static func _disable_rig_pixel_snap(rig: Node3D) -> void:
	if rig == null:
		return
	var solid_m := rig.get("solid") as ShaderMaterial
	if solid_m != null:
		solid_m.set_shader_parameter("snap_to_pixel_grid", false)
	var solid_occ_m := rig.get("solid_occ") as ShaderMaterial
	if solid_occ_m != null:
		solid_occ_m.set_shader_parameter("snap_to_pixel_grid", false)
	var mats_d: Variant = rig.get("mats")
	if mats_d is Dictionary:
		for mv in (mats_d as Dictionary).values():
			if mv is ShaderMaterial:
				(mv as ShaderMaterial).set_shader_parameter("snap_to_pixel_grid", false)
	var occ_d: Variant = rig.get("occ_mats")
	if occ_d is Dictionary:
		for ov in (occ_d as Dictionary).values():
			if ov is ShaderMaterial:
				(ov as ShaderMaterial).set_shader_parameter("snap_to_pixel_grid", false)


static func _build_isolated_fixture_book(id: String, slot: String, display_dye: int) -> Variant:
	var VoxelBridge := preload("res://scripts/voxel_character/voxel_recipe_bridge.gd")
	var VoxelPatterns := preload("res://scripts/voxel_character/voxel_patterns.gd")
	var tmp_cl := Closet.new()
	tmp_cl.grant_garment(id, display_dye)
	tmp_cl.equip_garment(slot, id, display_dye)
	var book := VoxelBridge.book_from_recipe(tmp_cl.apply_to_recipe({}))
	book.tone = Color("#DFC29E")
	if _bare_skin_img == null:
		_bare_skin_img = VoxelPatterns.bare(book.tone)
	if _blank_face_img == null:
		_blank_face_img = VoxelPatterns.blank("face")
	book.images["skin"] = _bare_skin_img
	book.images["face"] = _blank_face_img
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
		book.glasses_id = id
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
		_add_box(root, Vector3(0, 0.80, -0.02), Vector3(0.38, 0.05, 0.34), oak, Vector3(deg_to_rad(10.0), 0.0, 0.0))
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
	if int(fnode.get_meta("shop_fixture_dye", -1)) == display_dye and String(fnode.get_meta("mannequin_garment_id", "")) == id:
		return true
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
	_disable_rig_pixel_snap(target_rig)
	if arig != null:
		_apply_accessory_rig_mask(arig, slot)
	fnode.set_meta("shop_fixture_dye", display_dye)
	fnode.set_meta("mannequin_garment_id", id)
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
			SeasonalForgeScript.merge_static_primitives(root, "MannequinStand", false)
			var rig := VoxelRig.new()
			rig.name = "MannequinRig"
			rig.position = Vector3(0.0, 0.11, 0.0)
			rig.rotation_degrees.y = 148.0 if slot == "back" else (-16.0 if slot == "clip" else 14.0)
			root.add_child(rig)
			rig.setup(book)
			_disable_rig_pixel_snap(rig)
			rig.set_process(false)
			root.set_meta("shop_fixture_kind", "mannequin")
			root.set_meta("mannequin_garment_id", id)
			root.set_meta("mannequin_slot", slot)
			root.set_meta("shop_fixture_dye", display_dye)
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
		_disable_rig_pixel_snap(arig)
		arig.set_process(false)
		_configure_accessory_rig_pose(root, arig, slot, brass, oak)
		SeasonalForgeScript.merge_static_primitives(root, "AccessoryStand", false)
		root.set_meta("shop_fixture_kind", "accessory_stand")
		root.set_meta("mannequin_garment_id", id)
		root.set_meta("mannequin_slot", slot)
		root.set_meta("shop_fixture_dye", display_dye)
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
		if kind == "tools":
			SeasonalForgeScript.merge_static_primitives(root, "ToolShelfFrame", false)
			var rack_pids := ["fishing_rod", "bug_net", "camp_axe_iron", "shovel", "watering_can"]
			for i in range(5):
				var x := (i - 2) * 0.52
				var v_shelf := IsleVoxelToolForgeScript.build_voxel_tool(rack_pids[i], "", 1, false, true)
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
			return root
		for i in range(5):
			var x := (i - 2) * 0.52
			_add_box(root, Vector3(x, 1.31, 0.13), Vector3(0.43, 0.58, 0.38), cream)
			_add_box(root, Vector3(x, 1.45, 0.34), Vector3(0.42, 0.17, 0.04), sage if i % 2 else brass)
			_add_sphere(root, Vector3(x, 1.2, 0.34), 0.075, Color("#BD5746"))
			_add_cyl(root, Vector3(x, 2.24, 0.04), 0.15, 0.22, 0.44, Color("#C26949"))
			_add_sphere(root, Vector3(x, 2.52, 0.04), 0.22, Color("#8AB05A") if i % 2 else sage)
		SeasonalForgeScript.merge_static_primitives(root, "ShopShelf", false)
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
	SeasonalForgeScript.merge_static_primitives(root, "ShopCounter", false)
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


static func _build_diy_recipe_card(root: Node3D) -> void:
	_add_box(root, Vector3(0.0, 0.28, 0.0), Vector3(0.62, 0.44, 0.10), Color("#F4E6C8"), Vector3(-0.18, 0.22, 0.0))
	_add_box(root, Vector3(0.0, 0.38, 0.05), Vector3(0.56, 0.14, 0.05), Color("#E4CCA2"), Vector3(-0.18, 0.22, 0.0))
	_add_sphere(root, Vector3(0.0, 0.28, 0.09), 0.11, Color("#E67A52"))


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


static func _build_specimen_trophy(root: Node3D, item_id: String, idef: Dictionary, db: IsleContentDBScript, catalog: ValleyCatalog = null) -> void:
	# Stepped walnut trophy plinth + golden brass nameplate + species-exact specimen:
	# Fish trophies mount crisp 2D pixel fish fitted to plinth width; Bug trophies mount real sculpted 3D procedural bugs!
	_add_box(root, Vector3(0.0, 0.05, 0.0), Vector3(0.62, 0.10, 0.46), Color("#5E3E2E"))
	_add_box(root, Vector3(0.0, 0.13, 0.0), Vector3(0.52, 0.08, 0.38), Color("#7D543D"))
	_add_box(root, Vector3(0.0, 0.08, 0.235), Vector3(0.26, 0.065, 0.03), Color("#EAC465"))
	_add_cyl(root, Vector3(0.0, 0.24, 0.0), 0.024, 0.030, 0.16, Color("#D8B058"))
	SeasonalForgeScript.merge_static_primitives(root, "TrophyPlinth", false)
	root.set_meta("is_specimen_trophy", true)
	var c_id := String(idef.get("specimen_critter_id", ""))
	if c_id.is_empty():
		if item_id.begins_with("model_fish_"):
			c_id = item_id.substr("model_".length())
		elif item_id.begins_with("model_bug_"):
			c_id = item_id.substr("model_".length())
	if not c_id.is_empty() and db != null and db.has_item(c_id):
		if c_id.begins_with("bug_") or db.get_item_category(c_id) == "bug":
			var sub3d = Bug3DScript.build_bug_node(c_id, db.get_bug(c_id), catalog, true, false)
			sub3d.position = Vector3(0.0, 0.28, 0.0)
			sub3d.scale = Vector3.ONE * 1.15
			root.add_child(sub3d)
			root.set_meta("critter_3d", true)
		else:
			var sub = CritterSpriteForgeScript.build_world_billboard_node(c_id, db)
			# Fit fish billboard cleanly atop the 0.62m walnut plinth (prevents 3.5m oarfish overhang)
			var max_w := 0.0
			for ch_m in sub.find_children("*", "MeshInstance3D", true, false):
				var mi_b := ch_m as MeshInstance3D
				if mi_b != null and mi_b.mesh != null:
					var bb := mi_b.mesh.get_aabb()
					max_w = maxf(max_w, bb.size.x * absf(mi_b.scale.x))
			if max_w > 0.72:
				sub.scale = Vector3.ONE * (0.72 / max_w)
			sub.position = Vector3(0.0, 0.24, 0.0)
			sub.set_meta("critter_2d_billboard", true)
			root.add_child(sub)
	else:
		var col_s := String(idef.get("color", "#EAC465"))
		_add_sphere(root, Vector3(0.0, 0.34, 0.0), 0.20, Color.html(col_s) if Color.html_is_valid(col_s) else Color("#EAC465"))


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


static func _parse_hex_col(hex_s: String, fallback: Color) -> Color:
	return Color.html(hex_s) if Color.html_is_valid(hex_s) else fallback


static func build_song_cover_image(song_def: Dictionary) -> Image:
	## Procedural 16x16 pastel geometric vinyl sleeve artwork (shared by 3D vinyl models & IsleConcertModal!).
	## Strictly zero #000000 pixels!
	var img := Image.create_empty(16, 16, false, Image.FORMAT_RGBA8)
	var cov: Dictionary = song_def.get("cover", {}) as Dictionary
	var bg := _parse_hex_col(String(cov.get("bg", "#EAF3F8")), Color("#EAF3F8"))
	var ca := _parse_hex_col(String(cov.get("a", "#68AEA8")), Color("#68AEA8"))
	var cb := _parse_hex_col(String(cov.get("b", "#F08A5D")), Color("#F08A5D"))
	var bd := Color("#422A2D")
	var motif := String(cov.get("motif", "wave_sun"))
	img.fill(bg)
	var rb_cols: Array[Color] = [Color("#E45B49"), Color("#F2A846"), Color("#F5DC62"), Color("#6BC484"), Color("#66A8D8")]
	for y in range(16):
		for x in range(16):
			if x == 0 or y == 0 or x == 15 or y == 15:
				img.set_pixel(x, y, bd)
				continue
			if motif == "rainbow_guitar":
				# Diagonal rainbow arc bands behind a warm acoustic guitar silhouette
				var diag := x + y
				if diag >= 5 and diag <= 14:
					var bi := clampi((diag - 5) / 2, 0, rb_cols.size() - 1)
					img.set_pixel(x, y, rb_cols[bi])
				var gx := x - 6
				var gy := y - 10
				if gx * gx + gy * gy <= 7:
					img.set_pixel(x, y, Color("#D89A58") if (gx * gx + gy * gy > 1) else Color("#422A2D"))
				elif abs((x - 6) + (y - 10)) <= 0 and x >= 8 and x <= 13 and y >= 3 and y <= 8:
					img.set_pixel(x, y, Color("#7A4E34"))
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
	var smat: StandardMaterial3D = _song_cover_mat_cache.get(song_id, null) as StandardMaterial3D
	if smat == null:
		var cov_img := build_song_cover_image(sdef)
		var cov_tex := ImageTexture.create_from_image(cov_img)
		smat = StandardMaterial3D.new()
		smat.albedo_texture = cov_tex
		smat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
		smat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		smat.cull_mode = BaseMaterial3D.CULL_DISABLED
		_song_cover_mat_cache[song_id] = smat
	if _song_cover_quad == null:
		_song_cover_quad = QuadMesh.new()
		_song_cover_quad.size = Vector2(0.49, 0.49)
	# Oak tabletop display easel bar + square vintage paper sleeve + protruding vinyl disc
	_add_box(root, Vector3(0.0, 0.025, 0.0), Vector3(0.56, 0.05, 0.14), Color("#C99862"))
	_add_box(root, Vector3(-0.06, 0.29, 0.0), Vector3(0.50, 0.50, 0.036), Color("#E8DFC8"))
	_add_m7_cyl(root, Vector3(0.14, 0.29, -0.004), 0.22, 0.22, 0.018, Color("#2F282A"), Vector3(90.0, 0.0, 0.0), 16)
	_add_m7_cyl(root, Vector3(0.14, 0.29, -0.004), 0.16, 0.16, 0.020, Color("#463D40"), Vector3(90.0, 0.0, 0.0), 16)
	var lbl_col := _parse_hex_col(String((sdef.get("cover", {}) as Dictionary).get("b", "#F08A5D")), Color("#F08A5D"))
	_add_m7_cyl(root, Vector3(0.14, 0.29, -0.004), 0.075, 0.075, 0.024, lbl_col, Vector3(90.0, 0.0, 0.0), 12)
	SeasonalForgeScript.merge_static_primitives(root, "VinylDiscBody", false)
	var front_art := MeshInstance3D.new()
	front_art.mesh = _song_cover_quad
	front_art.position = Vector3(-0.06, 0.29, 0.020)
	front_art.material_override = smat
	root.add_child(front_art)
	var back_art := MeshInstance3D.new()
	back_art.mesh = _song_cover_quad
	back_art.position = Vector3(-0.06, 0.29, -0.020)
	back_art.rotation_degrees = Vector3(0.0, 180.0, 0.0)
	back_art.material_override = smat
	root.add_child(back_art)


# ==============================================================================
# M7 Procedural 3D Models: 8 Mendelian Flowers, 6 Crops (1-3 yields), 9 Gyroids,
# 16 Cooking Prep/Dishes, & Seaside Cafe Drinks/Furniture (Zero Pure Black!)
# ==============================================================================

static func _m7_safe_col(c: Color) -> Color:
	return Color(maxf(c.r, 0.16), maxf(c.g, 0.12), maxf(c.b, 0.12), c.a)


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
		mat.emission = _m7_safe_col(emissive_col if emissive_col.a > 0.01 else col)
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
		mat.emission = _m7_safe_col(emissive_col if emissive_col.a > 0.01 else col)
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
	## Carbon §2.4 + G6: Sculptural plated regional & floral dishes (zero flat decals, zero pure black!).
	if _try_build_g6_regional_dish(root, item_id):
		return
	# Ceramic plate or cast-iron skillet base
	var is_pot := item_id in ["dish_carrot_potage", "dish_seafood_ajillo", "dish_veggie_curry", "dish_pine_mushroom_potage", "dish_seafood_chowder"]
	var is_jar := item_id in ["dish_apple_jam", "dish_peach_jelly", "dish_acorn_herb_tea"]
	if is_jar:
		var fill_c := Color("#C95244") if item_id == "dish_apple_jam" else (Color("#8C623E") if item_id == "dish_acorn_herb_tea" else Color("#F6A4B0"))
		_add_m7_cyl(root, Vector3(0.0, 0.18, 0.0), 0.16, 0.15, 0.32, fill_c, Vector3.ZERO, 12)
		_add_m7_cyl(root, Vector3(0.0, 0.36, 0.0), 0.17, 0.17, 0.06, Color("#EAC465"), Vector3.ZERO, 12)
		_add_m7_petal_box(root, Vector3(0.0, 0.18, 0.155), Vector3(0.14, 0.10, 0.02), Color("#FAF4E6"))
		if HOT_STEAM_DISH_IDS.has(item_id):
			_attach_coffee_steam_quads(root, Vector3(0.0, 0.42, 0.0), 0.80)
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


static func _make_culinary_mat(col: Color, rough: float = 0.42, metallic: float = 0.0, em_energy: float = 0.0) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	var safe_c := _m7_safe_col(col)
	mat.albedo_color = safe_c
	mat.roughness = clampf(rough, 0.10, 0.95)
	mat.metallic = clampf(metallic, 0.0, 0.85)
	if em_energy > 0.01:
		mat.emission_enabled = true
		mat.emission = safe_c
		mat.emission_energy_multiplier = em_energy
	return mat


static func _add_culinary_cyl(
	parent: Node3D,
	pos: Vector3,
	top_r: float,
	bot_r: float,
	h: float,
	col: Color,
	rot_deg: Vector3 = Vector3.ZERO,
	segs: int = 16,
	rough: float = 0.34,
	metallic: float = 0.0,
	em_e: float = 0.0
) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = top_r
	cm.bottom_radius = bot_r
	cm.height = h
	cm.radial_segments = segs
	mi.mesh = cm
	mi.position = pos
	mi.rotation_degrees = rot_deg
	mi.material_override = _make_culinary_mat(col, rough, metallic, em_e)
	parent.add_child(mi)
	return mi


static func _add_culinary_box(
	parent: Node3D,
	pos: Vector3,
	sz: Vector3,
	col: Color,
	rot_deg: Vector3 = Vector3.ZERO,
	rough: float = 0.46,
	metallic: float = 0.0,
	em_e: float = 0.0
) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = sz
	mi.mesh = bm
	mi.position = pos
	mi.rotation_degrees = rot_deg
	mi.material_override = _make_culinary_mat(col, rough, metallic, em_e)
	parent.add_child(mi)
	return mi


static func _add_culinary_sphere(
	parent: Node3D,
	pos: Vector3,
	r: float,
	sc: Vector3,
	col: Color,
	rot_deg: Vector3 = Vector3.ZERO,
	rough: float = 0.38,
	metallic: float = 0.0,
	em_e: float = 0.0
) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = r
	sm.height = r * 2.0
	sm.radial_segments = 12
	sm.rings = 7
	mi.mesh = sm
	mi.position = pos
	mi.scale = sc
	mi.rotation_degrees = rot_deg
	mi.material_override = _make_culinary_mat(col, rough, metallic, em_e)
	parent.add_child(mi)
	return mi


static func _add_hollow_ring(
	parent: Node3D,
	y0: float,
	r0_in: float,
	r0_out: float,
	y1: float,
	r1_in: float,
	r1_out: float,
	col: Color,
	segs: int = 18,
	rough: float = 0.26,
	metallic: float = 0.0,
	offset: Vector3 = Vector3.ZERO
) -> MeshInstance3D:
	## Watertight single-sided (CULL_BACK) hollow revolution frustum ring with true concave inner wall,
	## convex outer wall, and top/bottom annular caps — merges cleanly into PaletteMeshBatcher!
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var n_seg: int = maxi(8, segs)
	for i in range(n_seg):
		var a0: float = float(i) * TAU / float(n_seg)
		var a1: float = float(i + 1) * TAU / float(n_seg)
		var c0 := cos(a0)
		var s0 := sin(a0)
		var c1 := cos(a1)
		var s1 := sin(a1)

		var p0_out := Vector3(c0 * r0_out, y0, s0 * r0_out)
		var p1_out := Vector3(c1 * r0_out, y0, s1 * r0_out)
		var q0_out := Vector3(c0 * r1_out, y1, s0 * r1_out)
		var q1_out := Vector3(c1 * r1_out, y1, s1 * r1_out)

		var p0_in := Vector3(c0 * r0_in, y0, s0 * r0_in)
		var p1_in := Vector3(c1 * r0_in, y0, s1 * r0_in)
		var q0_in := Vector3(c0 * r1_in, y1, s0 * r1_in)
		var q1_in := Vector3(c1 * r1_in, y1, s1 * r1_in)

		var am: float = (a0 + a1) * 0.5
		var out_dir := Vector3(cos(am), 0.0, sin(am))
		_emit_culinary_quad(st, p0_out, p1_out, q1_out, q0_out, out_dir)
		_emit_culinary_quad(st, p1_in, p0_in, q0_in, q1_in, -out_dir)
		_emit_culinary_quad(st, q0_in, q0_out, q1_out, q1_in, Vector3.UP)
		_emit_culinary_quad(st, p0_out, p0_in, p1_in, p1_out, Vector3.DOWN)

	st.index()
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.position = offset
	mi.material_override = _make_culinary_mat(col, rough, metallic)
	parent.add_child(mi)
	return mi


static func _emit_culinary_quad(st: SurfaceTool, v0: Vector3, v1: Vector3, v2: Vector3, v3: Vector3, outward_hint: Vector3) -> void:
	var n := (v1 - v0).cross(v2 - v0)
	var nl := n.length()
	if nl <= 1e-7:
		return
	n /= nl
	if n.dot(outward_hint) >= 0.0:
		for v in [v0, v1, v2, v0, v2, v3]:
			st.set_normal(n)
			st.add_vertex(v)
	else:
		var nf := -n
		for v in [v0, v2, v1, v0, v3, v2]:
			st.set_normal(nf)
			st.add_vertex(v)


static func _add_scallion_ring(parent: Node3D, pos: Vector3, sc: float = 1.0) -> void:
	_add_hollow_ring(parent, -0.004 * sc, 0.011 * sc, 0.023 * sc, 0.006 * sc, 0.011 * sc, 0.023 * sc, Color("#56AE52"), 10, 0.42, 0.0, pos)


static func _build_procedural_custom_dish(root: Node3D, dna_variant: String, db: IsleContentDBScript = null) -> void:
	## Procedural 3D Culinary Plating Grammar v2:
	## True hollow double-walled glazed vessels, glossy broths/jams, crimped pastry crusts,
	## and 17 multi-part sculpted Ghibli/Nintendo miniature food motifs + steam wisps.
	var ev := ProceduralCookingScript.evaluate_dna(dna_variant, db)
	var glaze_d := ProceduralCookingScript.get_glaze_def(String(ev.get("glaze", "cream")))
	var glaze_id := String(glaze_d.get("id", "cream"))
	var vessel_c := Color.html(String(glaze_d.get("vessel_hex", "#FAF6EE")))
	var rim_c := Color.html(String(glaze_d.get("rim_hex", "#E8C058")))
	var tray_c := Color.html(String(glaze_d.get("tray_hex", "#B88454")))
	var base_hex := String(ev.get("base_hex", "#E6B86A"))
	var base_c := Color.html(base_hex) if Color.html_is_valid(base_hex) else Color("#E6B86A")
	var form_kind := String(ev.get("form_kind", "stew_pot"))
	var seed_idx := posmod(int(ev.get("seed", 0)), 4)
	var is_hot := bool(ev.get("is_hot", true))
	var profiles: Array = ev.get("profiles", []) as Array
	var cream_w := Color("#FAF6EE")
	var herb_g := Color("#5CA654")
	var inner_wall_c := vessel_c.darkened(0.24) if glaze_id != "iron" else Color("#2F323C")
	var rim_metal := 0.35 if glaze_id in ["cream", "iron"] else 0.08

	match form_kind:
		"jam_jar":
			# Faceted artisanal glass preserve jar + jewel fruit chunks inside + pleated cloth bonnet + twine & fresh garnish
			var jam_deep := base_c.darkened(0.14)
			var jam_glow := base_c.lightened(0.16)
			_add_culinary_cyl(root, Vector3(0.0, 0.018, 0.0), 0.148, 0.136, 0.032, Color("#DCECF2"), Vector3.ZERO, 12, 0.16)
			_add_culinary_cyl(root, Vector3(0.0, 0.165, 0.0), 0.158, 0.148, 0.275, jam_deep, Vector3.ZERO, 12, 0.16, 0.0, 0.06)
			_add_hollow_ring(root, 0.025, 0.150, 0.166, 0.305, 0.154, 0.170, jam_glow.lerp(Color("#E6F4F8"), 0.38), 12, 0.14)
			# Pleated gingham/linen fabric bonnet draped over lid + golden twine tie
			_add_culinary_cyl(root, Vector3(0.0, 0.334, 0.0), 0.164, 0.178, 0.056, vessel_c, Vector3.ZERO, 14, 0.62)
			for fi in range(10):
				var fa: float = float(fi) * TAU / 10.0
				_add_culinary_sphere(root, Vector3(cos(fa) * 0.168, 0.312, sin(fa) * 0.168), 0.026, Vector3(1.0, 0.72, 1.0), vessel_c.darkened(0.06 if fi % 2 == 0 else 0.0), Vector3.ZERO, 0.64)
			_add_hollow_ring(root, 0.324, 0.160, 0.182, 0.340, 0.160, 0.182, rim_c, 14, 0.38, rim_metal)
			_add_culinary_sphere(root, Vector3(0.0, 0.364, 0.0), 0.152, Vector3(1.0, 0.22, 1.0), vessel_c.lightened(0.08), Vector3.ZERO, 0.60)
			# Front cream parchment label with stamped fruit dot
			_add_culinary_box(root, Vector3(0.0, 0.168, 0.164), Vector3(0.154, 0.112, 0.016), cream_w, Vector3.ZERO, 0.72)
			_add_culinary_box(root, Vector3(0.0, 0.168, 0.170), Vector3(0.132, 0.088, 0.008), rim_c.lightened(0.22), Vector3.ZERO, 0.68)
			_add_culinary_sphere(root, Vector3(0.0, 0.170, 0.175), 0.024, Vector3(1.0, 1.0, 0.45), base_c, Vector3.ZERO, 0.32)
			if not profiles.is_empty():
				_add_culinary_motif(root, profiles[0] as Dictionary, Vector3(0.205, 0.048, 0.115), 18.0 + float(seed_idx) * 24.0, 0.92)
			return

		"teapot_set":
			# Molded hollow-rimmed wooden tea tray + plump teapot with curved 2-joint spout & arched handle + hollow filled teacup!
			var tray_bed := tray_c.darkened(0.14)
			_add_culinary_box(root, Vector3(0.0, 0.016, 0.0), Vector3(0.56, 0.026, 0.39), tray_bed, Vector3.ZERO, 0.58)
			for rail in [
				[Vector3(0.0, 0.030, -0.185), Vector3(0.58, 0.024, 0.028)],
				[Vector3(0.0, 0.030, 0.185), Vector3(0.58, 0.024, 0.028)],
				[Vector3(-0.276, 0.030, 0.0), Vector3(0.028, 0.024, 0.342)],
				[Vector3(0.276, 0.030, 0.0), Vector3(0.028, 0.024, 0.342)],
			]:
				_add_culinary_box(root, rail[0] as Vector3, rail[1] as Vector3, tray_c.lightened(0.08), Vector3.ZERO, 0.52)
			# Plump glazed teapot (-0.115, y, -0.015)
			_add_culinary_cyl(root, Vector3(-0.115, 0.044, -0.015), 0.095, 0.088, 0.030, rim_c, Vector3.ZERO, 14, 0.28, rim_metal)
			_add_culinary_sphere(root, Vector3(-0.115, 0.158, -0.015), 0.138, Vector3(1.08, 0.86, 1.08), vessel_c, Vector3.ZERO, 0.22)
			_add_hollow_ring(root, 0.246, 0.064, 0.092, 0.264, 0.068, 0.096, rim_c, 14, 0.26, rim_metal, Vector3(-0.115, 0.0, -0.015))
			_add_culinary_sphere(root, Vector3(-0.115, 0.268, -0.015), 0.070, Vector3(1.0, 0.42, 1.0), vessel_c.lightened(0.10), Vector3.ZERO, 0.22)
			_add_culinary_sphere(root, Vector3(-0.115, 0.304, -0.015), 0.026, Vector3.ONE, rim_c, Vector3.ZERO, 0.24, 0.38)
			# Curved 2-segment pouring spout (+X) & 3-bar arched loop handle (-X)
			_add_culinary_cyl(root, Vector3(0.018, 0.158, -0.015), 0.026, 0.040, 0.095, vessel_c, Vector3(0.0, 0.0, -54.0), 10, 0.22)
			_add_culinary_cyl(root, Vector3(0.062, 0.205, -0.015), 0.018, 0.024, 0.065, vessel_c.lightened(0.08), Vector3(0.0, 0.0, -26.0), 10, 0.22)
			_add_culinary_box(root, Vector3(-0.246, 0.214, -0.015), Vector3(0.065, 0.024, 0.028), rim_c, Vector3(0.0, 0.0, 14.0), 0.32, rim_metal)
			_add_culinary_box(root, Vector3(-0.274, 0.158, -0.015), Vector3(0.024, 0.105, 0.028), rim_c, Vector3.ZERO, 0.32, rim_metal)
			_add_culinary_box(root, Vector3(-0.244, 0.106, -0.015), Vector3(0.062, 0.024, 0.028), rim_c, Vector3(0.0, 0.0, -14.0), 0.32, rim_metal)
			# Matching saucer + TRUE HOLLOW porcelain teacup (+0.145, y, +0.045) with recessed gleaming tea liquor
			var cup_p := Vector3(0.145, 0.0, 0.045)
			_add_culinary_cyl(root, cup_p + Vector3(0.0, 0.040, 0.0), 0.102, 0.068, 0.020, cream_w, Vector3.ZERO, 14, 0.24)
			_add_hollow_ring(root, 0.046, 0.086, 0.108, 0.056, 0.092, 0.112, rim_c, 14, 0.26, rim_metal, cup_p)
			_add_culinary_cyl(root, cup_p + Vector3(0.0, 0.092, 0.0), 0.074, 0.054, 0.076, vessel_c, Vector3.ZERO, 14, 0.22)
			_add_hollow_ring(root, 0.128, 0.064, 0.078, 0.168, 0.072, 0.086, vessel_c, 14, 0.22, 0.0, cup_p)
			_add_hollow_ring(root, 0.130, 0.061, 0.066, 0.164, 0.068, 0.073, inner_wall_c, 14, 0.28, 0.0, cup_p)
			_add_hollow_ring(root, 0.165, 0.070, 0.088, 0.174, 0.071, 0.088, rim_c, 14, 0.24, rim_metal, cup_p)
			var tea_liq := base_c.lerp(Color("#D87E38"), 0.25)
			_add_culinary_cyl(root, cup_p + Vector3(0.0, 0.144, 0.0), 0.066, 0.064, 0.012, tea_liq, Vector3.ZERO, 12, 0.14, 0.0, 0.08)
			for ti in range(mini(2, profiles.size())):
				var tpos := Vector3(0.115 + float(ti) * 0.085, 0.058, -0.095 + float(ti) * 0.025)
				_add_culinary_motif(root, profiles[ti] as Dictionary, tpos, float(seed_idx * 35 + ti * 48), 0.80)
			if is_hot:
				_attach_coffee_steam_quads(root, Vector3(0.145, 0.30, 0.045), 0.78)
			return

		"parfait_goblet":
			# Fluted crystal coupe goblet with true clear hollow rim collar, 4 dessert strata, whipped peaks & crispy wafer roll!
			_add_culinary_cyl(root, Vector3(0.0, 0.016, 0.0), 0.125, 0.138, 0.024, Color("#DCEEF6"), Vector3.ZERO, 16, 0.14)
			_add_hollow_ring(root, 0.024, 0.105, 0.138, 0.033, 0.108, 0.136, rim_c, 16, 0.24, rim_metal)
			_add_culinary_cyl(root, Vector3(0.0, 0.078, 0.0), 0.036, 0.052, 0.092, Color("#E4F2F8"), Vector3.ZERO, 12, 0.14)
			_add_culinary_sphere(root, Vector3(0.0, 0.082, 0.0), 0.046, Vector3(1.0, 0.62, 1.0), rim_c, Vector3.ZERO, 0.24, rim_metal)
			# 4 colorful layered dessert strata + scalloped clear coupe lip collar
			_add_culinary_cyl(root, Vector3(0.0, 0.156, 0.0), 0.106, 0.068, 0.076, Color("#C88A48"), Vector3.ZERO, 16, 0.42)
			var mid_c := vessel_c if glaze_id != "iron" else cream_w
			_add_culinary_cyl(root, Vector3(0.0, 0.222, 0.0), 0.128, 0.106, 0.062, mid_c, Vector3.ZERO, 16, 0.28)
			_add_culinary_cyl(root, Vector3(0.0, 0.282, 0.0), 0.148, 0.128, 0.060, base_c, Vector3.ZERO, 16, 0.18, 0.0, 0.05)
			_add_hollow_ring(root, 0.308, 0.142, 0.160, 0.352, 0.156, 0.172, Color("#E4F4FA"), 16, 0.12)
			# Swirled whipped-cream tiers + glossy berry coulis cap + crispy rolled wafer stick (`脆皮蛋卷`)
			_add_culinary_sphere(root, Vector3(0.0, 0.352, 0.0), 0.132, Vector3(1.0, 0.66, 1.0), Color("#FFFDF6"), Vector3.ZERO, 0.34)
			_add_culinary_sphere(root, Vector3(0.0, 0.418, 0.0), 0.086, Vector3(0.96, 0.78, 0.96), Color("#FFF9EE"), Vector3.ZERO, 0.34)
			_add_culinary_sphere(root, Vector3(0.0, 0.470, 0.0), 0.044, Vector3(0.90, 0.95, 0.90), base_c.lightened(0.10), Vector3.ZERO, 0.20)
			_add_culinary_cyl(root, Vector3(0.072, 0.448, -0.032), 0.019, 0.019, 0.185, Color("#D6964A"), Vector3(16.0, float(seed_idx) * 20.0, -26.0), 10, 0.52)
			_add_culinary_cyl(root, Vector3(0.072, 0.448, -0.032), 0.0205, 0.0205, 0.052, Color("#96562C"), Vector3(16.0, float(seed_idx) * 20.0, -26.0), 10, 0.52)
			_scatter_culinary_motifs(root, profiles, seed_idx, 0.415, 0.102, 0.88)
			return

		"cookie_plate":
			# Scalloped rimmed dessert plate + artisanal jam-thumbprint & duo-tone shortbread cookies!
			_build_plated_dish_base(root, vessel_c, rim_c, inner_wall_c, rim_metal, 0.285)
			var biscuit_c := Color("#E4B06A").lerp(base_c, 0.24)
			var jam_dot_c := base_c.darkened(0.12)
			for ci in range(5):
				var ca: float = float(ci) * TAU / 5.0 + float(seed_idx) * 0.42
				var rad_c: float = 0.098 if ci < 4 else 0.015
				var cy_c: float = (0.074 + float(ci % 2) * 0.028) if ci < 4 else 0.126
				var tilt_c := Vector3(float((ci % 2) * 10 - 4), rad_to_deg(-ca), float(((ci + 1) % 2) * 9))
				var cpos := Vector3(cos(ca) * rad_c, cy_c, sin(ca) * rad_c)
				_add_culinary_cyl(root, cpos, 0.074, 0.078, 0.032, biscuit_c, tilt_c, 12, 0.58)
				_add_culinary_cyl(root, cpos + Vector3(0.0, 0.012, 0.0), 0.064, 0.064, 0.012, biscuit_c.lightened(0.14), tilt_c, 12, 0.55)
				_add_culinary_sphere(root, cpos + Vector3(0.0, 0.018, 0.0), 0.028, Vector3(1.0, 0.46, 1.0), jam_dot_c, tilt_c, 0.18)
			if not profiles.is_empty():
				_add_culinary_motif(root, profiles[0] as Dictionary, Vector3(0.11, 0.088, 0.09), float(seed_idx) * 40.0, 0.74)
			return

		"pancake_stack":
			# 3 plump duo-tone fluffy pancakes (pale fluffy sides + golden-brown seared tops) + cascading syrup drips & melting butter!
			_build_plated_dish_base(root, vessel_c, rim_c, inner_wall_c, rim_metal, 0.285)
			var syrup_c := base_c.darkened(0.22).lerp(Color("#9E4E24"), 0.55)
			for li in range(3):
				var py_l: float = 0.078 + float(li) * 0.058
				var pr_l: float = 0.176 - float(li) * 0.008
				_add_culinary_cyl(root, Vector3(0.0, py_l, 0.0), pr_l, pr_l * 0.98, 0.048, Color("#F4D496"), Vector3.ZERO, 16, 0.62)
				_add_culinary_sphere(root, Vector3(0.0, py_l + 0.018, 0.0), pr_l * 0.96, Vector3(1.0, 0.18, 1.0), Color("#D88A3C"), Vector3.ZERO, 0.46)
			# Glossy syrup pool + 4 cascading syrup drips down the stack sides
			_add_culinary_sphere(root, Vector3(0.0, 0.226, 0.0), 0.148, Vector3(1.0, 0.18, 1.0), syrup_c, Vector3.ZERO, 0.16, 0.0, 0.05)
			for di in range(4):
				var da: float = float(di) * 1.35 + 0.4 + float(seed_idx) * 0.5
				var dh: float = 0.065 + float(di % 2) * 0.045
				_add_culinary_cyl(root, Vector3(cos(da) * 0.164, 0.215 - dh * 0.5, sin(da) * 0.164), 0.016, 0.012, dh, syrup_c, Vector3.ZERO, 8, 0.16)
			# Melting golden butter pat + fresh garnish
			_add_culinary_box(root, Vector3(-0.01, 0.252, 0.01), Vector3(0.078, 0.036, 0.078), Color("#FCE67A"), Vector3(0.0, 22.0 + float(seed_idx) * 18.0, 0.0), 0.28)
			if profiles.size() > 0:
				_add_culinary_motif(root, profiles[0] as Dictionary, Vector3(0.085, 0.246, 0.045), float(seed_idx) * 35.0, 0.72)
			if is_hot:
				_attach_coffee_steam_quads(root, Vector3(0.0, 0.34, 0.0), 0.82)
			return

		"fruit_tart":
			# 14-flute scalloped golden sablé tart crust + glossy vanilla custard dome + jewel fruit fan & cream rosette!
			_build_plated_dish_base(root, vessel_c, rim_c, inner_wall_c, rim_metal, 0.285)
			var crust_c := Color("#DF9E4C")
			_add_culinary_cyl(root, Vector3(0.0, 0.086, 0.0), 0.215, 0.188, 0.064, crust_c, Vector3.ZERO, 16, 0.58)
			_add_hollow_ring(root, 0.104, 0.186, 0.222, 0.142, 0.194, 0.232, crust_c.lightened(0.08), 16, 0.56)
			for fi in range(14):
				var fa: float = float(fi) * TAU / 14.0
				_add_culinary_cyl(root, Vector3(cos(fa) * 0.218, 0.112, sin(fa) * 0.218), 0.024, 0.020, 0.066, crust_c.lightened(0.10 if fi % 2 == 0 else -0.04), Vector3.ZERO, 8, 0.56)
			# Glossy pastry custard bed + fruit glaze sheen
			_add_culinary_sphere(root, Vector3(0.0, 0.128, 0.0), 0.192, Vector3(1.0, 0.22, 1.0), Color("#FFF6DC"), Vector3.ZERO, 0.24)
			_scatter_culinary_motifs(root, profiles, seed_idx, 0.168, 0.098, 0.94)
			_add_culinary_sphere(root, Vector3(0.0, 0.188, 0.0), 0.042, Vector3(1.0, 0.72, 1.0), Color("#FFFDF8"), Vector3.ZERO, 0.30)
			_add_culinary_box(root, Vector3(0.04, 0.196, -0.02), Vector3(0.068, 0.016, 0.036), herb_g, Vector3(12.0, 28.0, -14.0), 0.42)
			return

		"pie_tart":
			# Hollow ceramic baking dish + 14-bead crimped golden pie rim + woven egg-wash lattice crust + bubbling filling!
			_add_culinary_cyl(root, Vector3(0.0, 0.064, 0.0), 0.248, 0.202, 0.108, vessel_c, Vector3.ZERO, 18, 0.24)
			_add_hollow_ring(root, 0.112, 0.226, 0.258, 0.156, 0.240, 0.276, rim_c, 18, 0.24, rim_metal)
			# Bubbling rich filling recessed inside crust
			var fill_c := base_c.darkened(0.22).lerp(Color("#B85830"), 0.35)
			_add_culinary_cyl(root, Vector3(0.0, 0.138, 0.0), 0.232, 0.222, 0.028, fill_c, Vector3.ZERO, 16, 0.22)
			_add_culinary_sphere(root, Vector3(0.0, 0.148, 0.0), 0.220, Vector3(1.0, 0.20, 1.0), Color("#C47A2C"), Vector3.ZERO, 0.52)
			# Woven golden egg-wash lattice strips
			var lat_rot: float = float(seed_idx) * 22.5
			var lat_basis := Basis.from_euler(Vector3(0.0, deg_to_rad(lat_rot), 0.0))
			for lx in [-0.095, 0.0, 0.095]:
				var sl: float = sqrt(maxf(0.04, 0.222 * 0.222 - lx * lx)) * 1.84
				_add_culinary_box(root, lat_basis * Vector3(lx, 0.182, 0.0), Vector3(0.034, 0.018, sl), Color("#E29A3E"), Vector3(0.0, lat_rot, 0.0), 0.42)
				_add_culinary_box(root, lat_basis * Vector3(0.0, 0.188, lx), Vector3(sl, 0.018, 0.034), Color("#D28630"), Vector3(0.0, lat_rot, 0.0), 0.42)
			# 12 plump crimped pastry beads ringing the outer pie lip!
			for bi in range(12):
				var ba: float = float(bi) * TAU / 12.0
				_add_culinary_sphere(root, Vector3(cos(ba) * 0.242, 0.162, sin(ba) * 0.242), 0.036, Vector3(1.18, 0.56, 0.96), Color("#DA8E36"), Vector3(0.0, rad_to_deg(-ba), 0.0), 0.46)
			if not profiles.is_empty():
				_add_culinary_motif(root, profiles[0] as Dictionary, Vector3(0.0, 0.208, 0.0), lat_rot, 0.96)
			_add_culinary_box(root, Vector3(0.105, 0.205, 0.075), Vector3(0.075, 0.016, 0.038), herb_g, Vector3(8.0, 26.0, 10.0), 0.42)
			if is_hot:
				_attach_coffee_steam_quads(root, Vector3(0.0, 0.36, 0.0), 0.86)
			return

		"salad_bowl":
			# Deep turned hollow glazed bowl + multi-shade tossed crisp greens + jewel motifs + porcelain dressing pitcher!
			_add_culinary_cyl(root, Vector3(0.0, 0.016, 0.0), 0.145, 0.135, 0.028, rim_c, Vector3.ZERO, 16, 0.28, rim_metal)
			_add_culinary_cyl(root, Vector3(0.0, 0.056, 0.0), 0.232, 0.145, 0.062, vessel_c, Vector3.ZERO, 18, 0.24)
			_add_hollow_ring(root, 0.082, 0.216, 0.238, 0.138, 0.248, 0.274, vessel_c, 18, 0.24)
			_add_hollow_ring(root, 0.084, 0.210, 0.218, 0.134, 0.240, 0.249, inner_wall_c, 18, 0.28)
			_add_hollow_ring(root, 0.135, 0.244, 0.278, 0.146, 0.246, 0.278, rim_c, 18, 0.24, rim_metal)
			# Multi-leaf tossed crisp greens bed recessed inside the hollow bowl
			_add_culinary_sphere(root, Vector3(0.0, 0.102, 0.0), 0.214, Vector3(1.0, 0.22, 1.0), Color("#6EAE5A"), Vector3.ZERO, 0.48)
			for li_s in range(7):
				var la: float = float(li_s) * TAU / 7.0 + float(seed_idx) * 0.35
				var leaf_c := Color("#8CD074") if li_s % 2 == 0 else Color("#589E52")
				_add_culinary_sphere(root, Vector3(cos(la) * 0.155, 0.128 + float(li_s % 2) * 0.010, sin(la) * 0.155), 0.068, Vector3(1.25, 0.32, 0.82), leaf_c, Vector3(14.0, rad_to_deg(-la), -12.0), 0.46)
			_scatter_culinary_motifs(root, profiles, seed_idx, 0.150, 0.108, 0.96)
			# Mini hollow dressing pitcher beside the bowl
			var dp := Vector3(0.248, 0.0, 0.175)
			_add_culinary_cyl(root, dp + Vector3(0.0, 0.038, 0.0), 0.052, 0.042, 0.068, cream_w, Vector3.ZERO, 12, 0.22)
			_add_hollow_ring(root, 0.068, 0.042, 0.056, 0.088, 0.046, 0.060, cream_w, 12, 0.22, 0.0, dp)
			_add_culinary_cyl(root, dp + Vector3(0.0, 0.074, 0.0), 0.043, 0.043, 0.010, base_c, Vector3.ZERO, 10, 0.16)
			return

		"sear_plate":
			# Wide rimmed bistro plate with hollow well + glossy pan-jus glaze + richly sculpted seared centerpiece + lemon & rosemary!
			_build_plated_dish_base(root, vessel_c, rim_c, inner_wall_c, rim_metal, 0.295)
			var jus_c := base_c.darkened(0.18).lerp(Color("#B85E2E"), 0.38)
			_add_culinary_cyl(root, Vector3(-0.01, 0.054, 0.01), 0.188, 0.188, 0.008, jus_c, Vector3.ZERO, 16, 0.16, 0.0, 0.04)
			var has_starch_bed := false
			for pf_s in profiles:
				if String((pf_s as Dictionary).get("role", "")) == "starch":
					has_starch_bed = true
					break
			if has_starch_bed and profiles.size() >= 2:
				_add_culinary_sphere(root, Vector3(0.0, 0.088, 0.0), 0.185, Vector3(1.06, 0.34, 0.98), base_c.lerp(Color("#F4D886"), 0.58), Vector3.ZERO, 0.46)
				_scatter_culinary_motifs(root, profiles, seed_idx, 0.142, 0.095, 1.02)
			else:
				_scatter_culinary_motifs(root, profiles, seed_idx, 0.098, 0.096, 1.12)
			# Crisp rosemary/herb sprig & citrus accent
			_add_culinary_box(root, Vector3(-0.115, 0.122, -0.075), Vector3(0.11, 0.014, 0.022), herb_g, Vector3(8.0, 32.0, 12.0), 0.44)
			_add_culinary_box(root, Vector3(-0.095, 0.128, -0.058), Vector3(0.075, 0.014, 0.020), herb_g.lightened(0.14), Vector3(12.0, 8.0, 16.0), 0.44)
			if is_hot:
				_attach_coffee_steam_quads(root, Vector3(0.0, 0.32, 0.0), 0.84)
			return

		_:
			# "stew_pot": True hollow clay/enamel donabe pot on wooden trivet + recessed glistening broth + wooden ladle + chunky motifs!
			_add_culinary_cyl(root, Vector3(0.0, 0.014, 0.0), 0.228, 0.236, 0.024, tray_c, Vector3.ZERO, 16, 0.58)
			_add_hollow_ring(root, 0.024, 0.196, 0.238, 0.034, 0.198, 0.236, tray_c.lightened(0.10), 16, 0.56)
			# Lower pot belly (up to recessed broth line y=0.164)
			_add_culinary_cyl(root, Vector3(0.0, 0.096, 0.0), 0.252, 0.206, 0.136, vessel_c, Vector3.ZERO, 18, 0.24)
			# TRUE HOLLOW upper pot wall (y=0.156..0.206) + dark concave inner glaze liner + plump overhanging ceramic lip!
			_add_hollow_ring(root, 0.156, 0.222, 0.254, 0.204, 0.228, 0.262, vessel_c, 18, 0.22)
			_add_hollow_ring(root, 0.158, 0.216, 0.224, 0.202, 0.221, 0.229, inner_wall_c, 18, 0.28)
			_add_hollow_ring(root, 0.202, 0.218, 0.272, 0.216, 0.222, 0.270, rim_c, 18, 0.22, rim_metal)
			# Sculpted looped ear handles on left & right
			for h_side in [-1.0, 1.0]:
				_add_culinary_box(root, Vector3(h_side * 0.276, 0.174, -0.038), Vector3(0.056, 0.024, 0.024), rim_c, Vector3.ZERO, 0.26, rim_metal)
				_add_culinary_box(root, Vector3(h_side * 0.276, 0.174, 0.038), Vector3(0.056, 0.024, 0.024), rim_c, Vector3.ZERO, 0.26, rim_metal)
				_add_culinary_box(root, Vector3(h_side * 0.296, 0.174, 0.0), Vector3(0.024, 0.028, 0.100), rim_c, Vector3.ZERO, 0.26, rim_metal)
			# Deep glossy simmering broth recessed 4.2 cm BELOW the pot lip!
			var broth_c := base_c.darkened(0.14).lerp(Color("#C87428"), 0.36)
			var col_dist: float = Vector3(broth_c.r - vessel_c.r, broth_c.g - vessel_c.g, broth_c.b - vessel_c.b).length()
			if col_dist < 0.22:
				broth_c = broth_c.lightened(0.20) if vessel_c.v < 0.65 else broth_c.darkened(0.22)
			_add_culinary_cyl(root, Vector3(0.0, 0.166, 0.0), 0.218, 0.214, 0.016, broth_c, Vector3.ZERO, 16, 0.20)
			_add_hollow_ring(root, 0.172, 0.115, 0.168, 0.175, 0.118, 0.166, broth_c.lightened(0.16), 14, 0.20)
			# Wooden soup ladle (`木汤勺`) resting across the back-right hollow pot lip!
			var ladle_c := Color("#8C5430")
			_add_culinary_sphere(root, Vector3(0.095, 0.176, -0.065), 0.046, Vector3(1.10, 0.42, 0.92), ladle_c.darkened(0.10), Vector3(12.0, -32.0, 18.0), 0.48)
			_add_culinary_box(root, Vector3(0.205, 0.226, -0.135), Vector3(0.22, 0.018, 0.026), ladle_c, Vector3(0.0, 32.0, 22.0), 0.48)
			# Floating motifs half-submerged in the recessed broth + fresh scallion rings!
			_scatter_culinary_motifs(root, profiles, seed_idx, 0.194, 0.096, 1.02)
			_add_scallion_ring(root, Vector3(-0.075, 0.178, 0.095), 1.0)
			_add_scallion_ring(root, Vector3(0.045, 0.179, 0.112), 0.88)
			_add_scallion_ring(root, Vector3(-0.115, 0.178, -0.045), 0.92)
			if is_hot:
				_attach_coffee_steam_quads(root, Vector3(0.0, 0.36, 0.0), 0.88)


static func _build_plated_dish_base(
	root: Node3D,
	vessel_c: Color,
	rim_c: Color,
	inner_wall_c: Color,
	rim_metal: float,
	outer_r: float = 0.285
) -> void:
	## True recessed bistro porcelain plate: foot ring + inner well floor + sloped hollow flange + accent rim band.
	var well_r: float = outer_r * 0.72
	_add_culinary_cyl(root, Vector3(0.0, 0.014, 0.0), well_r * 0.92, well_r * 0.88, 0.024, vessel_c.darkened(0.10), Vector3.ZERO, 18, 0.28)
	_add_culinary_cyl(root, Vector3(0.0, 0.036, 0.0), well_r, well_r * 0.94, 0.026, vessel_c, Vector3.ZERO, 18, 0.22)
	_add_hollow_ring(root, 0.036, well_r * 0.96, well_r + 0.018, 0.064, outer_r - 0.016, outer_r, vessel_c, 18, 0.22)
	_add_hollow_ring(root, 0.045, well_r * 0.95, well_r * 0.99, 0.052, well_r * 0.98, well_r * 1.02, inner_wall_c.lerp(rim_c, 0.5), 18, 0.26)
	_add_hollow_ring(root, 0.062, outer_r - 0.020, outer_r + 0.004, 0.070, outer_r - 0.018, outer_r + 0.004, rim_c, 18, 0.22, rim_metal)


static func _scatter_culinary_motifs(
	root: Node3D,
	profiles: Array,
	seed_idx: int,
	base_y: float,
	radius: float,
	scale_mult: float = 1.0
) -> void:
	if profiles.is_empty():
		return
	var visual_profs: Array[Dictionary] = []
	for pv in profiles:
		var pd := pv as Dictionary
		if String(pd.get("role", "")) == "sweetener" and profiles.size() > 1:
			continue
		visual_profs.append(pd)
	if visual_profs.is_empty():
		visual_profs.append(profiles[0] as Dictionary)

	var placements: Array[Dictionary] = []
	for vp in visual_profs:
		placements.append(vp)
		if int(vp.get("qty", 1)) >= 2 and placements.size() < 5:
			placements.append(vp)
		if placements.size() >= 5:
			break
	if placements.size() == 1:
		placements.append(visual_profs[0])

	var n := placements.size()
	var yaw_off := float(seed_idx) * 0.785398
	for i in range(n):
		var pf := placements[i]
		var is_hero_fish: bool = (i == 0 and String(pf.get("motif", "")) in ["whole_fish", "fish_fillet"])
		var pos := Vector3(0.0, base_y, 0.0)
		var rot_y := float(i * 58 + seed_idx * 37)
		if is_hero_fish:
			pos = Vector3(-0.01, base_y + 0.016, -0.015)
			rot_y = -18.0 + float(seed_idx) * 24.0
		elif (seed_idx == 2 and i == 0 and n >= 3):
			pos = Vector3(0.0, base_y + 0.016, -0.01)
		elif seed_idx == 1 and not is_hero_fish:
			var t := (float(i) / float(maxi(1, n - 1))) - 0.5
			pos = Vector3(t * radius * 2.02, base_y + float(i % 2) * 0.010, -t * radius * 1.28 + sin(float(i) * 2.1) * 0.032)
		else:
			var ring_i: int = (i - 1) if (i > 0 and (String((placements[0] as Dictionary).get("motif", "")) in ["whole_fish", "fish_fillet"])) else i
			var ring_n: int = maxi(1, (n - 1) if (String((placements[0] as Dictionary).get("motif", "")) in ["whole_fish", "fish_fillet"] and n > 1) else n)
			var ang := yaw_off + float(ring_i) * TAU / float(ring_n) + (0.45 if ring_n < n else 0.0)
			var r_cur := radius * (1.06 if ring_n < n else (0.78 if (seed_idx == 3 and i % 2 == 1) else 1.0))
			pos = Vector3(cos(ang) * r_cur, base_y + float(i % 2) * 0.009, sin(ang) * r_cur)
		_add_culinary_motif(root, pf, pos, rot_y, scale_mult * (1.05 if is_hero_fish else 0.94))


static func _add_culinary_motif(root: Node3D, prof: Dictionary, pos: Vector3, yaw_deg: float, sc: float = 1.0) -> void:
	var motif := String(prof.get("motif", "veggie_chunk"))
	var m_hex := String(prof.get("motif_hex", "#E68E3C"))
	var a_hex := String(prof.get("accent_hex", "#5CA654"))
	var col := Color.html(m_hex) if Color.html_is_valid(m_hex) else Color("#E68E3C")
	var acc := Color.html(a_hex) if Color.html_is_valid(a_hex) else Color("#5CA654")
	var piv := Node3D.new()
	piv.position = pos
	piv.rotation_degrees = Vector3(0.0, yaw_deg, 0.0)
	root.add_child(piv)

	match motif:
		"whole_fish":
			# Sculpted golden-seared whole fish: plump torso, silver-cream belly, forked tail fin, dorsal fin, 3 char grill bars & lemon wheel!
			var skin_c := col.lerp(Color("#C86E38"), 0.42)
			var sear_c := Color("#5A3424")
			_add_culinary_sphere(piv, Vector3(-0.012 * sc, 0.012 * sc, 0.0), 0.078 * sc, Vector3(1.62, 0.56, 0.76), skin_c, Vector3(6.0, 0.0, 4.0), 0.42)
			_add_culinary_sphere(piv, Vector3(-0.010 * sc, 0.001 * sc, 0.008 * sc), 0.072 * sc, Vector3(1.48, 0.36, 0.74), Color("#F6EAD2"), Vector3(6.0, 0.0, 4.0), 0.48)
			# Forked V-tail fin (+X) & crisp dorsal ridge + dark plum eye (-X)
			_add_culinary_box(piv, Vector3(0.118 * sc, 0.022 * sc, -0.018 * sc), Vector3(0.056 * sc, 0.014 * sc, 0.042 * sc), skin_c.darkened(0.14), Vector3(14.0, 26.0, 18.0), 0.50)
			_add_culinary_box(piv, Vector3(0.118 * sc, 0.016 * sc, 0.022 * sc), Vector3(0.056 * sc, 0.014 * sc, 0.042 * sc), skin_c.darkened(0.14), Vector3(-12.0, -24.0, 14.0), 0.50)
			_add_culinary_box(piv, Vector3(-0.005 * sc, 0.044 * sc, -0.012 * sc), Vector3(0.078 * sc, 0.022 * sc, 0.014 * sc), skin_c.darkened(0.12), Vector3(12.0, 0.0, 0.0), 0.48)
			_add_culinary_sphere(piv, Vector3(-0.088 * sc, 0.022 * sc, 0.032 * sc), 0.013 * sc, Vector3.ONE, Color("#362628"), Vector3.ZERO, 0.25)
			# 3 diagonal charcoal sear marks across the golden skin
			for si_f in [-1, 0, 1]:
				_add_culinary_box(piv, Vector3(float(si_f) * 0.036 * sc, 0.048 * sc, 0.004 * sc), Vector3(0.013 * sc, 0.010 * sc, 0.074 * sc), sear_c, Vector3(6.0, 24.0, 0.0), 0.62)
			# Two-tone lemon slice (rind + bright juicy pulp)
			_add_culinary_cyl(piv, Vector3(0.055 * sc, 0.026 * sc, 0.062 * sc), 0.040 * sc, 0.040 * sc, 0.014 * sc, Color("#F4C438"), Vector3(22.0, 14.0, -18.0), 12, 0.36)
			_add_culinary_cyl(piv, Vector3(0.055 * sc, 0.028 * sc, 0.062 * sc), 0.031 * sc, 0.031 * sc, 0.015 * sc, Color("#FFF49C"), Vector3(22.0, 14.0, -18.0), 10, 0.26)

		"fish_fillet":
			# Thick golden-crusted fish steak with flaky coral-cream flesh, grill char bars & melting herb-butter pat!
			_add_culinary_box(piv, Vector3(0.0, 0.010 * sc, 0.0), Vector3(0.165 * sc, 0.038 * sc, 0.088 * sc), Color("#F4D4B4"), Vector3(4.0, 0.0, 0.0), 0.48)
			_add_culinary_box(piv, Vector3(0.0, 0.028 * sc, 0.0), Vector3(0.168 * sc, 0.016 * sc, 0.090 * sc), col.lerp(Color("#C46234"), 0.45), Vector3(4.0, 0.0, 0.0), 0.38)
			for si_k in [-1, 0, 1]:
				_add_culinary_box(piv, Vector3(float(si_k) * 0.042 * sc, 0.036 * sc, 0.0), Vector3(0.012 * sc, 0.008 * sc, 0.082 * sc), Color("#5C3424"), Vector3(4.0, 26.0, 0.0), 0.60)
			_add_culinary_box(piv, Vector3(0.025 * sc, 0.042 * sc, 0.008 * sc), Vector3(0.038 * sc, 0.018 * sc, 0.038 * sc), Color("#FCE67A"), Vector3(4.0, 22.0, 0.0), 0.26)
			_add_culinary_box(piv, Vector3(0.022 * sc, 0.052 * sc, 0.006 * sc), Vector3(0.036 * sc, 0.010 * sc, 0.020 * sc), Color("#58A852"), Vector3(8.0, -18.0, 10.0), 0.44)

		"clam_shell":
			# Hinged V-open twin sea-blue shells revealing plump ivory clam pearl & coral roe!
			var sh_c := col.lerp(Color("#76A4B8"), 0.35)
			_add_culinary_sphere(piv, Vector3(0.0, 0.004 * sc, 0.008 * sc), 0.058 * sc, Vector3(1.16, 0.34, 0.88), sh_c.darkened(0.10), Vector3(6.0, 0.0, 0.0), 0.36)
			_add_culinary_sphere(piv, Vector3(0.0, 0.028 * sc, -0.016 * sc), 0.058 * sc, Vector3(1.16, 0.34, 0.88), sh_c.lightened(0.10), Vector3(-36.0, 0.0, 0.0), 0.34)
			_add_culinary_sphere(piv, Vector3(0.0, 0.016 * sc, 0.006 * sc), 0.032 * sc, Vector3(1.08, 0.68, 0.92), Color("#FCF0D8"), Vector3.ZERO, 0.28)
			_add_culinary_sphere(piv, Vector3(0.018 * sc, 0.018 * sc, 0.016 * sc), 0.018 * sc, Vector3(1.1, 0.65, 0.9), Color("#EE7A56"), Vector3.ZERO, 0.26)

		"prawn_curl":
			# 4-part articulated C-curved coral shrimp with ivory band & twin crimson tail fan!
			var pr_c := Color("#EE7458")
			_add_culinary_sphere(piv, Vector3(-0.028 * sc, 0.016 * sc, -0.014 * sc), 0.034 * sc, Vector3(1.25, 0.82, 0.88), pr_c, Vector3(0.0, 22.0, 8.0), 0.28)
			_add_culinary_sphere(piv, Vector3(0.012 * sc, 0.018 * sc, -0.022 * sc), 0.030 * sc, Vector3(1.18, 0.78, 0.84), Color("#FAF0E2"), Vector3(0.0, -14.0, 6.0), 0.30)
			_add_culinary_sphere(piv, Vector3(0.038 * sc, 0.015 * sc, 0.006 * sc), 0.025 * sc, Vector3(1.15, 0.74, 0.80), pr_c, Vector3(0.0, -58.0, 4.0), 0.28)
			_add_culinary_box(piv, Vector3(0.032 * sc, 0.014 * sc, 0.036 * sc), Vector3(0.036 * sc, 0.010 * sc, 0.024 * sc), Color("#D8443C"), Vector3(8.0, 28.0, 0.0), 0.34)

		"mushroom_cap":
			# Plump domed shiitake / chanterelle cap with iconic ivory cross-scored star cut (`十字花刀`)!
			var cap_c := col.darkened(0.06)
			var tilt_m := Vector3(14.0, 0.0, -10.0)
			_add_culinary_cyl(piv, Vector3(0.0, -0.006 * sc, 0.0), 0.020 * sc, 0.024 * sc, 0.034 * sc, Color("#F4E8D2"), tilt_m, 8, 0.55)
			_add_culinary_sphere(piv, Vector3(0.0, 0.016 * sc, 0.0), 0.056 * sc, Vector3(1.06, 0.56, 1.06), cap_c, tilt_m, 0.44)
			_add_culinary_box(piv, Vector3(0.0, 0.042 * sc, 0.0), Vector3(0.068 * sc, 0.010 * sc, 0.014 * sc), Color("#FAF0DA"), tilt_m + Vector3(0.0, 18.0, 0.0), 0.50)
			_add_culinary_box(piv, Vector3(0.0, 0.042 * sc, 0.0), Vector3(0.014 * sc, 0.010 * sc, 0.068 * sc), Color("#FAF0DA"), tilt_m + Vector3(0.0, 18.0, 0.0), 0.50)

		"pumpkin_dice":
			# Golden-orange kabocha wedge with dark forest-green outer rind skin!
			_add_culinary_box(piv, Vector3(0.0, 0.016 * sc, 0.0), Vector3(0.084 * sc, 0.044 * sc, 0.054 * sc), col, Vector3(10.0, 0.0, -8.0), 0.48)
			_add_culinary_box(piv, Vector3(0.0, 0.014 * sc, 0.026 * sc), Vector3(0.086 * sc, 0.042 * sc, 0.014 * sc), Color("#3E6E42"), Vector3(10.0, 0.0, -8.0), 0.52)

		"tomato_wedge":
			# Plump ruby tomato wedge + lighter juicy heart + tiny green calyx leaf!
			_add_culinary_sphere(piv, Vector3(0.0, 0.016 * sc, 0.0), 0.048 * sc, Vector3(1.16, 0.78, 0.86), col, Vector3(8.0, 0.0, 10.0), 0.24)
			_add_culinary_sphere(piv, Vector3(0.008 * sc, 0.022 * sc, 0.012 * sc), 0.032 * sc, Vector3(1.05, 0.65, 0.70), col.lightened(0.22), Vector3(8.0, 0.0, 10.0), 0.20)
			_add_culinary_box(piv, Vector3(-0.018 * sc, 0.044 * sc, 0.0), Vector3(0.034 * sc, 0.012 * sc, 0.022 * sc), acc, Vector3(0.0, 24.0, 14.0), 0.44)

		"carrot_coin":
			# Decorative 5-petal flower-notched carrot medallion (`梅花胡萝卜`)!
			var cr_t := Vector3(12.0, 0.0, -10.0)
			for ci_p in range(5):
				var ca_p: float = float(ci_p) * TAU / 5.0
				_add_culinary_cyl(piv, Vector3(cos(ca_p) * 0.022 * sc, 0.012 * sc, sin(ca_p) * 0.022 * sc), 0.026 * sc, 0.026 * sc, 0.022 * sc, col, cr_t, 8, 0.36)
			_add_culinary_cyl(piv, Vector3(0.0, 0.014 * sc, 0.0), 0.022 * sc, 0.022 * sc, 0.024 * sc, Color("#F8BC54"), cr_t, 8, 0.34)

		"potato_wedge":
			# Russet skin-on roasted potato boat with fluffy golden interior & melting butter!
			_add_culinary_sphere(piv, Vector3(0.0, 0.014 * sc, 0.0), 0.056 * sc, Vector3(1.30, 0.62, 0.84), Color("#A86E3E"), Vector3(6.0, 0.0, 6.0), 0.58)
			_add_culinary_sphere(piv, Vector3(0.0, 0.022 * sc, 0.0), 0.048 * sc, Vector3(1.22, 0.52, 0.74), Color("#F6DF96"), Vector3(6.0, 0.0, 6.0), 0.48)
			_add_culinary_box(piv, Vector3(0.0, 0.040 * sc, 0.0), Vector3(0.028 * sc, 0.014 * sc, 0.028 * sc), acc, Vector3(0.0, 20.0, 0.0), 0.44)

		"berry_cluster":
			# Trio of glossy plump jewel berries + tiny fresh mint leaf!
			_add_culinary_sphere(piv, Vector3(-0.014 * sc, 0.018 * sc, 0.008 * sc), 0.038 * sc, Vector3.ONE, col, Vector3.ZERO, 0.20)
			_add_culinary_sphere(piv, Vector3(0.024 * sc, 0.014 * sc, 0.014 * sc), 0.033 * sc, Vector3.ONE, col.darkened(0.16), Vector3.ZERO, 0.20)
			_add_culinary_sphere(piv, Vector3(0.006 * sc, 0.024 * sc, -0.020 * sc), 0.031 * sc, Vector3.ONE, col.lightened(0.10), Vector3.ZERO, 0.20)
			_add_culinary_box(piv, Vector3(-0.026 * sc, 0.032 * sc, -0.016 * sc), Vector3(0.044 * sc, 0.012 * sc, 0.024 * sc), acc, Vector3(14.0, -28.0, 18.0), 0.42)

		"fruit_slice":
			# Layered peel + juicy cream-gold flesh fruit wedge!
			_add_culinary_sphere(piv, Vector3(0.0, 0.016 * sc, 0.008 * sc), 0.052 * sc, Vector3(1.22, 0.62, 0.72), col, Vector3(14.0, 0.0, -10.0), 0.28)
			_add_culinary_sphere(piv, Vector3(0.0, 0.020 * sc, -0.004 * sc), 0.045 * sc, Vector3(1.14, 0.54, 0.64), Color("#FFF4D4").lerp(col, 0.28), Vector3(14.0, 0.0, -10.0), 0.24)

		"coconut_shard":
			# Brown cocoa-shell outer backing + snow-white coconut flesh slice!
			var ct_r := Vector3(-16.0, 0.0, -20.0)
			_add_culinary_box(piv, Vector3(0.0, 0.020 * sc, 0.009 * sc), Vector3(0.088 * sc, 0.062 * sc, 0.014 * sc), Color("#7A4E32"), ct_r, 0.60)
			_add_culinary_box(piv, Vector3(0.0, 0.022 * sc, -0.003 * sc), Vector3(0.084 * sc, 0.058 * sc, 0.018 * sc), Color("#FFFDF8"), ct_r, 0.36)

		"kelp_ribbon":
			# Tied deep-jade kombu knot + silky ivory tofu cube with scallion!
			_add_culinary_box(piv, Vector3(-0.015 * sc, 0.012 * sc, 0.0), Vector3(0.125 * sc, 0.022 * sc, 0.058 * sc), col, Vector3(4.0, 12.0, 0.0), 0.36)
			_add_culinary_box(piv, Vector3(-0.015 * sc, 0.016 * sc, 0.0), Vector3(0.024 * sc, 0.028 * sc, 0.064 * sc), Color("#ECD8A8"), Vector3(4.0, 12.0, 0.0), 0.48)
			_add_culinary_box(piv, Vector3(0.048 * sc, 0.020 * sc, 0.026 * sc), Vector3(0.052 * sc, 0.036 * sc, 0.052 * sc), Color("#FFFDF6"), Vector3(0.0, -16.0, 0.0), 0.34)

		"sea_grapes":
			# Upright jade stem with 6 glistening emerald caviar-grape beads!
			_add_culinary_cyl(piv, Vector3(0.0, 0.020 * sc, 0.0), 0.009 * sc, 0.011 * sc, 0.052 * sc, Color("#4C8E52"), Vector3(10.0, 0.0, 8.0), 6, 0.40)
			for gi in range(6):
				var ga: float = float(gi) * TAU / 5.0
				var gy: float = (0.012 + float(gi) * 0.007) * sc
				var gr: float = (0.026 - float(gi % 2) * 0.004) * sc
				_add_culinary_sphere(piv, Vector3(cos(ga) * 0.024 * sc, gy, sin(ga) * 0.024 * sc), gr, Vector3.ONE, col.lightened(0.08 if gi % 2 == 0 else -0.06), Vector3.ZERO, 0.16)

		"flower_blossom":
			# 5 sculpted tilted petals around a golden stamen crown + green sepal!
			_add_culinary_box(piv, Vector3(-0.026 * sc, 0.006 * sc, 0.016 * sc), Vector3(0.048 * sc, 0.010 * sc, 0.024 * sc), acc, Vector3(8.0, -28.0, 10.0), 0.44)
			for pi in range(5):
				var pa: float = float(pi) * TAU / 5.0
				_add_culinary_sphere(piv, Vector3(cos(pa) * 0.028 * sc, 0.014 * sc, sin(pa) * 0.028 * sc), 0.025 * sc, Vector3(1.18, 0.48, 0.92), col, Vector3(12.0, rad_to_deg(-pa), 0.0), 0.34)
			_add_culinary_sphere(piv, Vector3(0.0, 0.022 * sc, 0.0), 0.018 * sc, Vector3(1.0, 0.75, 1.0), Color("#F8D452"), Vector3.ZERO, 0.30)

		"acorn_nut":
			_add_culinary_sphere(piv, Vector3(0.0, 0.016 * sc, 0.0), 0.040 * sc, Vector3(0.96, 1.14, 0.96), col, Vector3(10.0, 0.0, -8.0), 0.32)
			_add_culinary_sphere(piv, Vector3(0.0, 0.036 * sc, 0.0), 0.044 * sc, Vector3(1.04, 0.48, 1.04), acc.darkened(0.28), Vector3(10.0, 0.0, -8.0), 0.58)
			_add_culinary_cyl(piv, Vector3(0.0, 0.052 * sc, 0.0), 0.007 * sc, 0.009 * sc, 0.018 * sc, acc.darkened(0.32), Vector3(10.0, 0.0, -8.0), 6, 0.58)

		_:
			_add_culinary_box(piv, Vector3(0.0, 0.014 * sc, 0.0), Vector3(0.064 * sc, 0.030 * sc, 0.054 * sc), col, Vector3(6.0, 0.0, -6.0), 0.42)
			_add_culinary_sphere(piv, Vector3(0.018 * sc, 0.028 * sc, 0.006 * sc), 0.032 * sc, Vector3(1.35, 0.32, 0.72), acc, Vector3(10.0, 28.0, 12.0), 0.42)
			_add_culinary_sphere(piv, Vector3(-0.012 * sc, 0.026 * sc, -0.012 * sc), 0.026 * sc, Vector3(1.25, 0.32, 0.68), acc.lightened(0.14), Vector3(-8.0, -24.0, 14.0), 0.42)


static func _build_gyroid_fragment(root: Node3D) -> void:
	_add_m7_sphere_scaled(root, Vector3(0.0, 0.16, 0.0), 0.18, Vector3(1.15, 0.85, 0.75), Color("#C88A66"), Vector3(14, 18, 0))
	_add_m7_petal_box(root, Vector3(-0.05, 0.18, 0.12), Vector3(0.045, 0.045, 0.04), Color("#332425"))
	_add_m7_petal_box(root, Vector3(0.06, 0.17, 0.12), Vector3(0.045, 0.045, 0.04), Color("#332425"))


const GYROID_VARIANT_COLORS := {
	"sky": Color("#7EB8D4"),
	"mint": Color("#88C4A8"),
	"cream": Color("#EFE6D2"),
	"terracotta": Color("#C87454"),
	"moss": Color("#689862"),
	"oak": Color("#C49460"),
	"walnut": Color("#7A5238"),
	"ochre": Color("#E0B24C"),
	"rose": Color("#D48A9E"),
	"amber": Color("#DF9C48"),
	"ivory": Color("#F4ECE0"),
	"sage": Color("#8EB89A"),
	"olive": Color("#8C9A52"),
	"slate": Color("#6E7E90"),
	"clay": Color("#B87654"),
	"rust": Color("#B4543E"),
	"bronze": Color("#9E7246"),
	"celadon": Color("#8EC4B4"),
	"cobalt": Color("#547EB8"),
	"pearl": Color("#EAE6EC"),
	"apricot": Color("#F0A878"),
	"brass": Color("#D8B454"),
	"copper": Color("#C87852"),
	"verdigris": Color("#5CA898"),
	"gold": Color("#F0C84C"),
	"lemon": Color("#F2DA64"),
	"teal": Color("#4E9CA4"),
	"berry": Color("#B85878"),
	"coral": Color("#D87872"),
	"espresso": Color("#78503C"),
}


static func _build_gyroid_sculpture(root: Node3D, item_id: String, variant_override: String = "") -> void:
	## Carbon §2.3: 9 musical gyroids with standard 4-pivot rig (`BodyPivot`, `HeadCrownPivot`, `LeftArmPivot`, `RightArmPivot`) & #332425 face!
	var main_c := Color("#DFB48C")
	var hi_c := Color("#FAF0DC")
	var crown_c := Color("#EAC465")
	match item_id:
		"gyroid_bubbloid": main_c = Color("#7EB8D4"); hi_c = Color("#CBE8F6"); crown_c = Color("#FAF6EE")
		"gyroid_woodtok": main_c = Color("#689862"); hi_c = Color("#98C882"); crown_c = Color("#F29AB0")
		"gyroid_marimba": main_c = Color("#C89EB8"); hi_c = Color("#EED8E6"); crown_c = Color("#EAC465")
		"gyroid_shaker": main_c = Color("#E6BE5A"); hi_c = Color("#FCE494"); crown_c = Color("#6EAE5A")
		"gyroid_bassboom": main_c = Color("#C87454"); hi_c = Color("#E6A27C"); crown_c = Color("#F6EFE0")
		"gyroid_ocarina": main_c = Color("#8EB89A"); hi_c = Color("#C4E0C8"); crown_c = Color("#5B886C")
		"gyroid_chimebell": main_c = Color("#DFB48C"); hi_c = Color("#FAF0DC"); crown_c = Color("#EAC465")
		"gyroid_springboing": main_c = Color("#F0A858"); hi_c = Color("#FCE0A8"); crown_c = Color("#FFF0B8")
		"gyroid_beidou": main_c = Color("#78503C"); hi_c = Color("#38645E"); crown_c = Color("#EAC465")
	var vkey := variant_override.strip_edges().to_lower()
	if not vkey.is_empty() and GYROID_VARIANT_COLORS.has(vkey):
		main_c = GYROID_VARIANT_COLORS[vkey] as Color
		if not (item_id == "gyroid_beidou" and vkey == "espresso"):
			hi_c = main_c.lightened(0.28)
		if vkey in ["brass", "copper", "verdigris", "gold", "bronze"]:
			crown_c = main_c.lightened(0.18)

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
	SeasonalForgeScript.merge_static_primitives(body, "GyroidBodyMesh", false)
	SeasonalForgeScript.merge_static_primitives(crown, "GyroidCrownMesh", false)


static func _attach_coffee_steam_quads(parent: Node3D, pos: Vector3, sc: float = 1.0) -> void:
	if _steam_mat == null:
		var sh := load("res://shaders/coffee_steam.gdshader") as Shader
		if sh == null:
			return
		_steam_mat = ShaderMaterial.new()
		_steam_mat.shader = sh
	if _steam_quad == null:
		_steam_quad = QuadMesh.new()
		_steam_quad.size = Vector2(0.24, 0.40)
	for i in range(2):
		var mi := MeshInstance3D.new()
		mi.mesh = _steam_quad
		mi.position = pos
		mi.scale = Vector3(sc, sc, 1.0)
		mi.rotation_degrees.y = 45.0 if i == 0 else -45.0
		mi.material_override = _steam_mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		parent.add_child(mi)


static func _build_walnut_communal_table(root: Node3D) -> void:
	## Warm walnut & antique-brass long communal cafe table segment (3.12m x 1.24m x 0.80m).
	## Joined end-to-end in pairs to form the grand 7.0m centerpiece communal table in Harbor's 26x20m cafe!
	_add_m7_petal_box(root, Vector3(0.0, 0.76, 0.0), Vector3(3.12, 0.09, 1.24), Color("#7A4E34"))
	_add_m7_petal_box(root, Vector3(0.0, 0.71, 0.0), Vector3(2.96, 0.06, 1.08), Color("#583828"))
	# Warm cream woven linen runner + subtle brass center trim
	_add_m7_petal_box(root, Vector3(0.0, 0.812, 0.0), Vector3(3.04, 0.016, 0.38), Color("#F4E7CF"))
	_add_m7_petal_box(root, Vector3(0.0, 0.822, 0.17), Vector3(3.02, 0.008, 0.025), Color("#C99A58"))
	_add_m7_petal_box(root, Vector3(0.0, 0.822, -0.17), Vector3(3.02, 0.008, 0.025), Color("#C99A58"))
	# Sturdy walnut trestle legs + lower brass foot stretcher
	for lx in [-1.22, 1.22]:
		for lz in [-0.42, 0.42]:
			_add_m7_petal_box(root, Vector3(lx, 0.36, lz), Vector3(0.11, 0.70, 0.11), Color("#4E3226"))
		_add_m7_petal_box(root, Vector3(lx, 0.18, 0.0), Vector3(0.09, 0.09, 0.84), Color("#5A3B2C"))
	_add_m7_cyl(root, Vector3(0.0, 0.18, 0.0), 0.024, 0.024, 2.44, Color("#EAC465"), Vector3(0, 0, 90), 8, 0.42)
	# Cozy stacked coffee journal books accent near one end
	_add_m7_petal_box(root, Vector3(-0.78, 0.835, 0.02), Vector3(0.34, 0.04, 0.24), Color("#4A6B5C"), Vector3(0.0, 8.0, 0.0))
	_add_m7_petal_box(root, Vector3(-0.76, 0.870, 0.01), Vector3(0.28, 0.032, 0.20), Color("#D87B5A"), Vector3(0.0, -6.0, 0.0))


static func _build_cafe_item_or_prop(root: Node3D, item_id: String, catalog: ValleyCatalog = null, spawn_lights: bool = true, variant_override: String = "") -> void:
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
			var is_wide_hb := variant_override.strip_edges().to_lower() == "wide_harbor"
			if is_wide_hb:
				# Expanded 7.6m Harbor North Walnut Siphon Bar (seats 6 barstools cleanly!)
				_add_m7_petal_box(root, Vector3(0.0, 0.50, 0.0), Vector3(7.6, 0.98, 0.88), Color("#6E4834"))
				_add_m7_petal_box(root, Vector3(0.0, 1.02, 0.03), Vector3(7.78, 0.09, 1.02), Color("#4E3226"))
				for rx_w in [-3.65, 3.65]:
					_add_m7_petal_box(root, Vector3(rx_w, 0.50, -0.58), Vector3(0.88, 0.98, 1.25), Color("#6E4834"))
					_add_m7_petal_box(root, Vector3(rx_w, 1.02, -0.58), Vector3(1.02, 0.09, 1.35), Color("#4E3226"))
				_add_m7_cyl(root, Vector3(0.0, 0.16, 0.50), 0.028, 0.028, 7.4, Color("#EAC465"), Vector3(0, 0, 90), 8, 0.42)
				for si in range(25):
					var sx := -3.6 + float(si) * 0.30
					_add_m7_petal_box(root, Vector3(sx, 0.52, 0.45), Vector3(0.08, 0.86, 0.04), Color("#946244"))
			else:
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
				_add_m7_cyl(root, Vector3(px, 3.35, -0.18), 0.018, 0.018, 0.72, Color("#EAC465"), Vector3.ZERO, 8, 0.42)
				_add_m7_cyl(root, Vector3(px, 2.94, -0.18), 0.08, 0.24, 0.18, Color("#FFCA68"), Vector3.ZERO, 12, 0.0, Color("#FFD478"), 0.48)
			SeasonalForgeScript.merge_static_primitives(root, "CafePendantMesh", false)
			if spawn_lights:
				var pl := OmniLight3D.new()
				pl.position = Vector3(0.0, 2.72, -0.10)
				pl.light_color = Color("#FFB454"); pl.light_energy = 0.62; pl.omni_range = 5.4; pl.omni_attenuation = 1.6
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
	if item_id in ["toy_red_sparkler", "toy_blue_sparkler", "toy_fountain_firework", "toy_bubble_blower"]:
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
	if item_id == "rug_fish_medallion":
		# Genuine CIRCULAR braided ocean-tide medallion rug sized to fp=[2,2] (0.94m dia; zero indoor wall clip!)
		var rs := 0.44
		_add_m7_cyl(root, Vector3(0.0, 0.018, 0.0), 1.04 * rs, 1.06 * rs, 0.036, Color("#2E5C8A"), Vector3.ZERO, 20)
		_add_m7_cyl(root, Vector3(0.0, 0.025, 0.0), 0.88 * rs, 0.88 * rs, 0.038, Color("#F6EFE0"), Vector3.ZERO, 20)
		_add_m7_cyl(root, Vector3(0.0, 0.031, 0.0), 0.74 * rs, 0.74 * rs, 0.038, Color("#56A6C8"), Vector3.ZERO, 20)
		# Crisp sculpted swimming fish motif across the round medallion center
		_add_m7_sphere_scaled(root, Vector3(0.08 * rs, 0.056, 0.0), 0.28 * rs, Vector3(1.55, 0.12 / rs, 0.86), Color("#FAF2DC"))
		_add_m7_petal_box(root, Vector3(-0.36 * rs, 0.056, -0.10 * rs), Vector3(0.28 * rs, 0.032, 0.13 * rs), Color("#F0B850"), Vector3(0.0, 28.0, 0.0))
		_add_m7_petal_box(root, Vector3(-0.36 * rs, 0.056, 0.10 * rs), Vector3(0.28 * rs, 0.032, 0.13 * rs), Color("#F0B850"), Vector3(0.0, -28.0, 0.0))
		_add_m7_petal_box(root, Vector3(0.04 * rs, 0.056, -0.26 * rs), Vector3(0.30 * rs, 0.028, 0.10 * rs), Color("#F0B850"), Vector3(0.0, -10.0, 0.0))
		_add_m7_petal_box(root, Vector3(0.06 * rs, 0.056, 0.24 * rs), Vector3(0.22 * rs, 0.028, 0.09 * rs), Color("#F0B850"), Vector3(0.0, 12.0, 0.0))
		# Dark navy eye dot + gentle wave accent bars
		_add_m7_cyl(root, Vector3(0.28 * rs, 0.064, -0.05 * rs), 0.055 * rs, 0.055 * rs, 0.028, Color("#2A425E"), Vector3.ZERO, 10)
		_add_m7_petal_box(root, Vector3(0.0, 0.053, 0.48 * rs), Vector3(0.56 * rs, 0.022, 0.065 * rs), Color("#B8E4F0"))
		_add_m7_petal_box(root, Vector3(0.0, 0.053, -0.48 * rs), Vector3(0.56 * rs, 0.022, 0.065 * rs), Color("#B8E4F0"))
		return true
	if item_id == "rug_harvest_hearth":
		# Warm autumn woven plaid hearth rug sized cleanly to fp=[2,2] (0.94m x 0.64m w/ fringes; zero indoor wall clip!)
		var rh := 0.42
		_add_m7_petal_box(root, Vector3(0.0, 0.020, 0.0), Vector3(1.96 * rh, 0.040, 1.44 * rh), Color("#B65238"))
		_add_m7_petal_box(root, Vector3(0.0, 0.026, 0.0), Vector3(1.74 * rh, 0.038, 1.24 * rh), Color("#CC6642"))
		# Woven plaid grid bands (explicit "织格" tartan weave readable at 32x32!)
		for pz in [-0.36, 0.0, 0.36]:
			_add_m7_petal_box(root, Vector3(0.0, 0.042, pz * rh), Vector3(1.76 * rh, 0.020, 0.13 * rh), Color("#EAB64E"))
		for px in [-0.52, 0.0, 0.52]:
			_add_m7_petal_box(root, Vector3(px * rh, 0.046, 0.0), Vector3(0.14 * rh, 0.020, 1.26 * rh), Color("#F6EAD2"))
		# Dark cinnamon intersection weave accents
		for px in [-0.52, 0.0, 0.52]:
			for pz in [-0.36, 0.0, 0.36]:
				_add_m7_petal_box(root, Vector3(px * rh, 0.052, pz * rh), Vector3(0.14 * rh, 0.016, 0.13 * rh), Color("#863E2A"))
		# Cream woven end-fringe tassels along left (-X) and right (+X) edges
		for side_x in [-1.03, 1.03]:
			for fi in range(-4, 5):
				_add_m7_petal_box(root, Vector3(side_x * rh, 0.016, float(fi) * 0.155 * rh), Vector3(0.16 * rh, 0.020, 0.065 * rh), Color("#F2E4C8"))
		return true
	if item_id == "furn_outdoor_picnic_set":
		_add_m7_petal_box(root, Vector3(0.0, 0.025, 0.0), Vector3(1.36, 0.05, 1.36), main_c)
		_add_m7_petal_box(root, Vector3(0.0, 0.045, 0.0), Vector3(1.06, 0.03, 1.06), Color("#FAF4E6"))
		_add_m7_petal_box(root, Vector3(-0.28, 0.18, -0.18), Vector3(0.36, 0.24, 0.28), Color("#C4976B"))
		_add_m7_cyl(root, Vector3(0.24, 0.14, 0.16), 0.12, 0.12, 0.14, Color("#F9BFD0"))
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
	if item_id == "furn_pumpkin_throne":
		_add_m7_petal_box(root, Vector3(0.0, 0.26, 0.0), Vector3(0.54, 0.12, 0.48), Color("#5E3A28"))
		_add_m7_petal_box(root, Vector3(0.0, 0.56, -0.20), Vector3(0.52, 0.54, 0.10), main_c)
		_add_m7_petal_box(root, Vector3(0.0, 0.34, 0.0), Vector3(0.44, 0.06, 0.40), Color("#F8D466"))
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


# ==============================================================================
# G4 Keepsake Frames, G5 Living Habitats, G6 Regional & Floral Dishes,
# G7 Lake Creel & Tour Snorkel Rack, G10 Gallery Plinth
# (Forward+ & gl_compatibility parity: direct mesh/quad geometry,
#  translucent StandardMaterial3D glass, M1 warm color floor!)
# ==============================================================================

static func _make_glass_material(col: Color, rough: float = 0.14) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(
		maxf(col.r, 0.16),
		maxf(col.g, 0.14),
		maxf(col.b, 0.14),
		clampf(col.a, 0.16, 0.65)
	)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.roughness = clampf(rough, 0.08, 0.24)
	mat.metallic = 0.06
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
	mat.cull_mode = BaseMaterial3D.CULL_BACK
	mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_OPAQUE_ONLY
	return mat


static func _add_glass_box(parent: Node3D, pos: Vector3, sz: Vector3, col: Color, rot_deg: Vector3 = Vector3.ZERO, rough: float = 0.14, node_name: String = "GlassPanel") -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = node_name
	var bm := BoxMesh.new()
	bm.size = sz
	mi.mesh = bm
	mi.position = pos
	mi.rotation_degrees = rot_deg
	mi.material_override = _make_glass_material(col, rough)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi


static func _add_glass_cyl(parent: Node3D, pos: Vector3, r_top: float, r_bot: float, h: float, col: Color, segs: int = 16, rough: float = 0.14, node_name: String = "GlassCyl") -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = node_name
	var cm := CylinderMesh.new()
	cm.top_radius = r_top
	cm.bottom_radius = r_bot
	cm.height = h
	cm.radial_segments = segs
	mi.mesh = cm
	mi.position = pos
	mi.material_override = _make_glass_material(col, rough)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi


static func _add_glass_sphere(parent: Node3D, pos: Vector3, r: float, sc: Vector3, col: Color, rough: float = 0.12, node_name: String = "GlassDome") -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = node_name
	var sm := SphereMesh.new()
	sm.radius = r
	sm.height = r * 2.0
	sm.radial_segments = 16
	sm.rings = 10
	mi.mesh = sm
	mi.position = pos
	mi.scale = sc
	mi.material_override = _make_glass_material(col, rough)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi


static func _build_photo_quad_node(quad_size: Vector2, pos: Vector3, rot_deg: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var pq := MeshInstance3D.new()
	pq.name = "PhotoQuad"
	var qm := QuadMesh.new()
	qm.size = quad_size
	pq.mesh = qm
	pq.position = pos
	pq.rotation_degrees = rot_deg
	var pmat := StandardMaterial3D.new()
	pmat.albedo_color = Color("#EFE5D2")
	pmat.roughness = 0.72
	pmat.metallic = 0.0
	pmat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	pmat.cull_mode = BaseMaterial3D.CULL_BACK
	pq.material_override = pmat
	pq.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return pq


static func _build_keepsake_frame(root: Node3D, item_id: String) -> void:
	## G4 Keepsake Photo Frames: warm oak/linen Polaroid tabletop easel (1x1) & gallery wall frame (2x1).
	## Always preserves a direct MeshInstance3D child named "PhotoQuad" (1.6:1 UV-mapped QuadMesh matching 128x80).
	var oak_main := Color("#C99862")
	var oak_dark := Color("#8D5F3D")
	var oak_hi := Color("#E2BC8A")
	var linen_mat := Color("#F6EFE0")
	var linen_shade := Color("#E4D8C2")
	var brass_c := Color("#E6C05E")

	if item_id == "furn_keepsake_wall_frame":
		# 2x1 horizontal gallery keepsake wall frame (~0.92m W x 0.62m H, centered at y=0.34 facing +Z)
		# Back oak backing board + 4 mitered outer oak rails + archival cream linen mat + inner gold-oak fillet
		_add_m7_petal_box(root, Vector3(0.0, 0.34, -0.012), Vector3(0.88, 0.58, 0.028), oak_dark)
		_add_m7_petal_box(root, Vector3(0.0, 0.615, 0.008), Vector3(0.92, 0.055, 0.056), oak_main)
		_add_m7_petal_box(root, Vector3(0.0, 0.065, 0.008), Vector3(0.92, 0.055, 0.056), oak_main)
		_add_m7_petal_box(root, Vector3(-0.432, 0.34, 0.008), Vector3(0.056, 0.58, 0.056), oak_main)
		_add_m7_petal_box(root, Vector3(0.432, 0.34, 0.008), Vector3(0.056, 0.58, 0.056), oak_main)
		# Subtle beveled inner highlight rim
		_add_m7_petal_box(root, Vector3(0.0, 0.586, 0.032), Vector3(0.82, 0.016, 0.016), oak_hi)
		_add_m7_petal_box(root, Vector3(0.0, 0.094, 0.032), Vector3(0.82, 0.016, 0.016), oak_hi)
		# Cream linen gallery mat + subtle inner recessed bevel + small brass gallery plaque at bottom center
		_add_m7_petal_box(root, Vector3(0.0, 0.34, 0.018), Vector3(0.80, 0.50, 0.020), linen_mat)
		_add_m7_petal_box(root, Vector3(0.0, 0.34, 0.029), Vector3(0.73, 0.464, 0.010), linen_shade)
		_add_m7_petal_box(root, Vector3(0.0, 0.066, 0.040), Vector3(0.16, 0.032, 0.012), brass_c, Vector3.ZERO, Color(0.9, 0.75, 0.37, 0.0), 0.0, 0.45)
		# Top brass hanging hardware accent
		_add_m7_cyl(root, Vector3(-0.24, 0.652, -0.010), 0.016, 0.016, 0.024, brass_c, Vector3(90.0, 0.0, 0.0), 8, 0.45)
		_add_m7_cyl(root, Vector3(0.24, 0.652, -0.010), 0.016, 0.016, 0.024, brass_c, Vector3(90.0, 0.0, 0.0), 8, 0.45)
		SeasonalForgeScript.merge_static_primitives(root, "KeepsakeWallFrameMesh", false)
		var pq_wall := _build_photo_quad_node(Vector2(0.704, 0.44), Vector3(0.0, 0.34, 0.042), Vector3.ZERO)
		root.add_child(pq_wall)
		root.set_meta("photo_quad", pq_wall)
		root.set_meta("is_keepsake_frame", true)
		root.set_meta("frame_kind", "wall")
		return

	# 1x1 Tabletop Polaroid oak/linen easel frame (~0.42m W x 0.41m H, tilted -12° back for isometric readability!)
	# Grounded oak base rail + rear hinged easel strut
	_add_m7_petal_box(root, Vector3(0.0, 0.022, 0.045), Vector3(0.42, 0.044, 0.11), oak_dark)
	_add_m7_petal_box(root, Vector3(0.0, 0.048, 0.072), Vector3(0.40, 0.022, 0.036), oak_main)
	_add_m7_petal_box(root, Vector3(0.0, 0.145, -0.088), Vector3(0.085, 0.28, 0.028), oak_dark, Vector3(24.0, 0.0, 0.0))
	_add_m7_petal_box(root, Vector3(0.0, 0.016, -0.145), Vector3(0.11, 0.032, 0.06), oak_dark)
	# Tilted Polaroid board + oak frame rails + wider Polaroid bottom linen chin
	var tilt_deg := -12.0
	var tilt_b := Basis.from_euler(Vector3(deg_to_rad(tilt_deg), 0.0, 0.0))
	var board_c := Vector3(0.0, 0.228, 0.018)
	var board_rot := Vector3(tilt_deg, 0.0, 0.0)
	_add_m7_petal_box(root, board_c, Vector3(0.42, 0.36, 0.030), oak_main, board_rot)
	# Crisp slightly proud oak outer edge trim
	_add_m7_petal_box(root, board_c + tilt_b * Vector3(0.0, 0.172, 0.012), Vector3(0.43, 0.028, 0.028), oak_hi, board_rot)
	_add_m7_petal_box(root, board_c + tilt_b * Vector3(0.0, -0.172, 0.012), Vector3(0.43, 0.028, 0.028), oak_hi, board_rot)
	_add_m7_petal_box(root, board_c + tilt_b * Vector3(-0.202, 0.0, 0.012), Vector3(0.028, 0.36, 0.028), oak_main, board_rot)
	_add_m7_petal_box(root, board_c + tilt_b * Vector3(0.202, 0.0, 0.012), Vector3(0.028, 0.36, 0.028), oak_main, board_rot)
	# Warm cream Polaroid archival linen mat (extra thick chin below the photo!)
	_add_m7_petal_box(root, board_c + tilt_b * Vector3(0.0, 0.0, 0.016), Vector3(0.368, 0.312, 0.012), linen_mat, board_rot)
	_add_m7_petal_box(root, board_c + tilt_b * Vector3(0.0, -0.118, 0.023), Vector3(0.18, 0.016, 0.006), linen_shade, board_rot)
	# Tiny brass keepsake corner pins on lower Polaroid chin
	for sx in [-0.14, 0.14]:
		_add_m7_cyl(root, board_c + tilt_b * Vector3(sx, -0.118, 0.025), 0.010, 0.010, 0.010, brass_c, Vector3(90.0 + tilt_deg, 0.0, 0.0), 8, 0.45)
	SeasonalForgeScript.merge_static_primitives(root, "KeepsakePhotoFrameMesh", false)
	# 1.6:1 QuadMesh (0.32m x 0.20m) positioned cleanly on the upper Polaroid window above the linen chin!
	var pq_desk := _build_photo_quad_node(Vector2(0.32, 0.20), board_c + tilt_b * Vector3(0.0, 0.026, 0.028), board_rot)
	root.add_child(pq_desk)
	root.set_meta("photo_quad", pq_desk)
	root.set_meta("is_keepsake_frame", true)
	root.set_meta("frame_kind", "tabletop")


static func _attach_habitat_critter_bounds(root: Node3D, item_id: String, habitat_kind: String, habitat_cap: int) -> Node3D:
	var bounds: AABB = HABITAT_CRITTER_BOUNDS.get(item_id, AABB(Vector3(-0.24, 0.14, -0.14), Vector3(0.48, 0.24, 0.28))) as AABB
	var cb := Node3D.new()
	cb.name = "CritterBounds"
	cb.position = Vector3.ZERO
	cb.set_meta("bounds_aabb", bounds)
	cb.set_meta("bounds_center", bounds.get_center())
	cb.set_meta("bounds_size", bounds.size)
	cb.set_meta("habitat_kind", habitat_kind)
	cb.set_meta("habitat_cap", habitat_cap)
	root.add_child(cb)
	root.set_meta("critter_bounds", cb)
	root.set_meta("critter_bounds_aabb", bounds)
	root.set_meta("habitat_item_id", item_id)
	root.set_meta("habitat_kind", habitat_kind)
	root.set_meta("habitat_cap", habitat_cap)
	return cb


static func _build_habitat_enclosure(root: Node3D, item_id: String, item_meta: Dictionary = {}) -> void:
	## G5 Living Habitats (5 enclosures): crisp wooden/stone frames + translucent StandardMaterial3D glass
	## (TRANSPARENCY_ALPHA, roughness <= 0.25) + named CritterBounds container child!
	var scape: Dictionary = {}
	if item_meta.get("scape") is Dictionary:
		scape = item_meta["scape"] as Dictionary
	var light_mode := String(scape.get("lighting", "warm")).strip_edges().to_lower()
	var flora_mode := String(scape.get("flora", "default")).strip_edges().to_lower()
	var light_on := (light_mode != "off")
	var strip_col := Color("#D8F0FA") if light_mode == "cool" else Color("#FFE6A8")
	var strip_em := 0.55 if light_on else 0.0

	var wood_walnut := Color("#6E4B38")
	var wood_oak := Color("#B88552")
	var wood_hi := Color("#D6A872")
	var brass_c := Color("#DFB858")
	var stone_light := Color("#C9C1B0")
	var stone_mid := Color("#A49C8C")
	var stone_dark := Color("#787268")
	var sand_c := Color("#E2D2AE")
	var moss_c := Color("#5F9456")
	var moss_hi := Color("#7EB468")
	var kelp_c := Color("#4A8C64") if flora_mode != "coral" else Color("#E48878")
	var glass_aqua := Color(0.68, 0.90, 0.96, 0.24)
	var glass_clear := Color(0.84, 0.94, 0.92, 0.22)
	var water_surf := Color(0.54, 0.84, 0.92, 0.36)

	match item_id:
		"furn_aquarium_tabletop":
			# 2x1 tabletop oak/walnut aquarium (~0.88m W x 0.44m D x 0.51m H)
			_add_m7_petal_box(root, Vector3(0.0, 0.036, 0.0), Vector3(0.88, 0.072, 0.44), wood_walnut)
			_add_m7_petal_box(root, Vector3(0.0, 0.078, 0.0), Vector3(0.84, 0.020, 0.40), wood_oak)
			# Golden sand substrate, river pebbles, driftwood sprig & aquatic seagrass
			_add_m7_petal_box(root, Vector3(0.0, 0.104, 0.0), Vector3(0.76, 0.038, 0.32), sand_c)
			_add_m7_sphere_scaled(root, Vector3(-0.22, 0.132, -0.06), 0.055, Vector3(1.35, 0.65, 1.05), stone_mid)
			_add_m7_sphere_scaled(root, Vector3(0.24, 0.128, 0.05), 0.044, Vector3(1.2, 0.6, 0.95), stone_light)
			_add_m7_cyl(root, Vector3(-0.18, 0.19, -0.08), 0.016, 0.024, 0.18, Color("#886244"), Vector3(12.0, 0.0, -26.0), 7)
			for fx_v in [-0.28, -0.22, 0.26, 0.31]:
				var fx: float = float(fx_v)
				_add_m7_petal_box(root, Vector3(fx, 0.21, -0.09), Vector3(0.024, 0.18, 0.016), kelp_c, Vector3(0.0, 18.0 * signf(fx), -8.0 * signf(fx)))
			# Corner timber mullions + top oak hood rim + subtle emissive daylight tube
			for sx in [-0.41, 0.41]:
				for sz in [-0.19, 0.19]:
					_add_m7_petal_box(root, Vector3(sx, 0.275, sz), Vector3(0.036, 0.39, 0.036), wood_walnut)
			_add_m7_petal_box(root, Vector3(0.0, 0.482, 0.0), Vector3(0.88, 0.044, 0.44), wood_oak)
			_add_m7_petal_box(root, Vector3(0.0, 0.456, 0.0), Vector3(0.64, 0.018, 0.045), strip_col, Vector3.ZERO, strip_col, strip_em)
			SeasonalForgeScript.merge_static_primitives(root, "AquariumTabletopFrame", false)
			# Translucent water surface + 4 crisp glass walls (TRANSPARENCY_ALPHA, roughness <= 0.25)
			_add_glass_box(root, Vector3(0.0, 0.425, 0.0), Vector3(0.77, 0.010, 0.33), water_surf, Vector3.ZERO, 0.10, "WaterMeniscus")
			_add_glass_box(root, Vector3(0.0, 0.275, 0.190), Vector3(0.79, 0.36, 0.012), glass_aqua, Vector3.ZERO, 0.14, "GlassFront")
			_add_glass_box(root, Vector3(0.0, 0.275, -0.190), Vector3(0.79, 0.36, 0.012), glass_aqua, Vector3.ZERO, 0.14, "GlassBack")
			_add_glass_box(root, Vector3(-0.410, 0.275, 0.0), Vector3(0.012, 0.36, 0.35), glass_aqua, Vector3.ZERO, 0.14, "GlassLeft")
			_add_glass_box(root, Vector3(0.410, 0.275, 0.0), Vector3(0.012, 0.36, 0.35), glass_aqua, Vector3.ZERO, 0.14, "GlassRight")
			_attach_habitat_critter_bounds(root, item_id, "aquarium", 3)

		"furn_aquarium_panorama":
			# 4x2 grand museum panorama aquarium on slatted walnut cabinet (~1.84m W x 0.86m D x 1.35m H)
			_add_m7_petal_box(root, Vector3(0.0, 0.035, 0.0), Vector3(1.76, 0.070, 0.78), stone_dark)
			_add_m7_petal_box(root, Vector3(0.0, 0.295, 0.0), Vector3(1.82, 0.45, 0.84), wood_walnut)
			# 3 recessed front cabinet door panels + warm brass handles
			for dx in [-0.56, 0.0, 0.56]:
				_add_m7_petal_box(root, Vector3(dx, 0.295, 0.425), Vector3(0.48, 0.34, 0.025), wood_oak)
				_add_m7_sphere_scaled(root, Vector3(dx + 0.16, 0.31, 0.448), 0.024, Vector3.ONE, brass_c, Vector3.ZERO, Color(0.88, 0.72, 0.35, 0.0), 0.0, 0.48)
			_add_m7_petal_box(root, Vector3(0.0, 0.550, 0.0), Vector3(1.88, 0.062, 0.90), wood_hi)
			# Aquascape bed: sand ripples, boulders, arching driftwood, kelp ribbons & reef coral accent
			_add_m7_petal_box(root, Vector3(0.0, 0.605, 0.0), Vector3(1.70, 0.058, 0.72), sand_c)
			_add_m7_sphere_scaled(root, Vector3(-0.56, 0.665, -0.14), 0.11, Vector3(1.35, 0.72, 1.05), stone_mid)
			_add_m7_sphere_scaled(root, Vector3(0.48, 0.655, -0.10), 0.095, Vector3(1.25, 0.68, 1.0), stone_light)
			_add_m7_cyl(root, Vector3(-0.32, 0.76, -0.14), 0.026, 0.044, 0.42, Color("#845D40"), Vector3(8.0, 0.0, -42.0), 8)
			_add_m7_cyl(root, Vector3(0.56, 0.73, 0.10), 0.024, 0.032, 0.18, Color("#E48476"), Vector3(10.0, 0.0, 22.0), 8)
			_add_m7_cyl(root, Vector3(0.62, 0.77, 0.08), 0.020, 0.026, 0.14, Color("#EE9E8C"), Vector3(-6.0, 0.0, -28.0), 8)
			for kx_v in [-0.72, -0.64, -0.58, 0.62, 0.70]:
				var kx: float = float(kx_v)
				var kh := 0.34 if absf(kx) > 0.65 else 0.26
				_add_m7_petal_box(root, Vector3(kx, 0.62 + kh * 0.5, -0.24), Vector3(0.040, kh, 0.022), kelp_c, Vector3(0.0, 14.0 * signf(kx), -6.0 * signf(kx)))
			# Corner mullions + top walnut canopy + slim overhead daylight LED strip
			for sx in [-0.88, 0.88]:
				for sz in [-0.39, 0.39]:
					_add_m7_petal_box(root, Vector3(sx, 0.93, sz), Vector3(0.052, 0.70, 0.052), wood_walnut)
			_add_m7_petal_box(root, Vector3(0.0, 1.315, 0.0), Vector3(1.86, 0.072, 0.88), wood_walnut)
			_add_m7_petal_box(root, Vector3(0.0, 1.272, 0.0), Vector3(1.42, 0.024, 0.065), strip_col, Vector3.ZERO, strip_col, strip_em)
			SeasonalForgeScript.merge_static_primitives(root, "AquariumPanoramaFrame", false)
			_add_glass_box(root, Vector3(0.0, 1.225, 0.0), Vector3(1.72, 0.014, 0.74), water_surf, Vector3.ZERO, 0.10, "WaterMeniscus")
			_add_glass_box(root, Vector3(0.0, 0.93, 0.390), Vector3(1.72, 0.69, 0.014), glass_aqua, Vector3.ZERO, 0.14, "GlassFront")
			_add_glass_box(root, Vector3(0.0, 0.93, -0.390), Vector3(1.72, 0.69, 0.014), glass_aqua, Vector3.ZERO, 0.14, "GlassBack")
			_add_glass_box(root, Vector3(-0.880, 0.93, 0.0), Vector3(0.014, 0.69, 0.74), glass_aqua, Vector3.ZERO, 0.14, "GlassLeft")
			_add_glass_box(root, Vector3(0.880, 0.93, 0.0), Vector3(0.014, 0.69, 0.74), glass_aqua, Vector3.ZERO, 0.14, "GlassRight")
			_attach_habitat_critter_bounds(root, item_id, "aquarium", 6)

		"furn_terrarium_dome":
			# 2x2 Victorian glass cloche terrarium on carved oak & brass round tray (~0.84m dia x 0.78m H)
			_add_m7_cyl(root, Vector3(0.0, 0.032, 0.0), 0.42, 0.44, 0.064, wood_walnut, Vector3.ZERO, 18)
			_add_m7_cyl(root, Vector3(0.0, 0.082, 0.0), 0.39, 0.40, 0.044, wood_oak, Vector3.ZERO, 18)
			_add_m7_cyl(root, Vector3(0.0, 0.108, 0.0), 0.405, 0.405, 0.020, brass_c, Vector3.ZERO, 18, 0.45)
			# Interior mossy mound, river stone, angled perch twig, fern fronds & miniature cream toadstool
			_add_m7_cyl(root, Vector3(0.0, 0.128, 0.0), 0.34, 0.35, 0.042, Color("#6C503C"), Vector3.ZERO, 16)
			_add_m7_sphere_scaled(root, Vector3(-0.04, 0.155, -0.02), 0.24, Vector3(1.25, 0.36, 1.20), moss_c)
			_add_m7_sphere_scaled(root, Vector3(0.11, 0.172, 0.06), 0.075, Vector3(1.20, 0.72, 0.95), stone_light)
			_add_m7_cyl(root, Vector3(-0.04, 0.29, -0.04), 0.018, 0.028, 0.30, Color("#7A5236"), Vector3(14.0, 12.0, -32.0), 7)
			_add_m7_cyl(root, Vector3(0.04, 0.34, -0.01), 0.014, 0.020, 0.18, Color("#8E6242"), Vector3(-10.0, 0.0, 38.0), 6)
			for fi in range(5):
				var fa := float(fi) * TAU / 5.0
				_add_m7_petal_box(root, Vector3(cos(fa) * 0.17, 0.20, sin(fa) * 0.17), Vector3(0.11, 0.022, 0.055), moss_hi, Vector3(14.0, -rad_to_deg(fa), 24.0))
			_add_m7_cyl(root, Vector3(-0.14, 0.20, 0.12), 0.014, 0.018, 0.07, Color("#F4ECE0"), Vector3.ZERO, 8)
			_add_m7_sphere_scaled(root, Vector3(-0.14, 0.242, 0.12), 0.042, Vector3(1.1, 0.65, 1.1), Color("#E6826E"))
			# Slim brass meridian ribs & top finial ring framing the glass cloche cleanly
			for ri in range(4):
				var ra := float(ri) * PI * 0.5 + PI * 0.25
				_add_m7_cyl(root, Vector3(cos(ra) * 0.365, 0.28, sin(ra) * 0.365), 0.010, 0.010, 0.34, brass_c, Vector3.ZERO, 6, 0.45)
			_add_m7_cyl(root, Vector3(0.0, 0.445, 0.0), 0.368, 0.368, 0.018, brass_c, Vector3.ZERO, 18, 0.45)
			_add_m7_cyl(root, Vector3(0.0, 0.72, 0.0), 0.048, 0.062, 0.036, brass_c, Vector3.ZERO, 12, 0.48)
			_add_m7_sphere_scaled(root, Vector3(0.0, 0.76, 0.0), 0.032, Vector3.ONE, brass_c, Vector3.ZERO, strip_col, 0.28 if light_on else 0.0, 0.48)
			SeasonalForgeScript.merge_static_primitives(root, "TerrariumDomeFrame", false)
			# Translucent glass cloche wall + domed upper bell (TRANSPARENCY_ALPHA, roughness <= 0.25)
			_add_glass_cyl(root, Vector3(0.0, 0.28, 0.0), 0.36, 0.36, 0.34, glass_clear, 18, 0.13, "GlassWall")
			_add_glass_sphere(root, Vector3(0.0, 0.45, 0.0), 0.36, Vector3(1.0, 0.76, 1.0), glass_clear, 0.12, "GlassDome")
			_attach_habitat_critter_bounds(root, item_id, "terrarium", 3)

		"furn_terrarium_conservatory":
			# 4x2 Edwardian Wardian-case conservatory vivarium (~1.84m W x 0.86m D x 1.46m H)
			for lx in [-0.82, 0.82]:
				for lz in [-0.36, 0.36]:
					_add_m7_petal_box(root, Vector3(lx, 0.24, lz), Vector3(0.09, 0.48, 0.09), wood_walnut)
			_add_m7_petal_box(root, Vector3(0.0, 0.16, 0.0), Vector3(1.66, 0.045, 0.72), wood_oak)
			_add_m7_petal_box(root, Vector3(0.0, 0.485, 0.0), Vector3(1.86, 0.085, 0.88), wood_oak)
			# Deep woodland floor soil + velvet moss mounds + mossy stones + branching bug perches + fern clumps
			_add_m7_petal_box(root, Vector3(0.0, 0.555, 0.0), Vector3(1.70, 0.068, 0.72), Color("#6C503C"))
			_add_m7_sphere_scaled(root, Vector3(-0.46, 0.595, -0.06), 0.28, Vector3(1.45, 0.28, 1.05), moss_c)
			_add_m7_sphere_scaled(root, Vector3(0.42, 0.595, 0.04), 0.26, Vector3(1.35, 0.26, 1.00), moss_hi)
			_add_m7_sphere_scaled(root, Vector3(0.02, 0.62, -0.14), 0.13, Vector3(1.35, 0.75, 0.95), stone_mid)
			_add_m7_cyl(root, Vector3(-0.44, 0.82, -0.08), 0.026, 0.042, 0.48, Color("#7A5236"), Vector3(6.0, 0.0, -24.0), 8)
			_add_m7_cyl(root, Vector3(0.46, 0.78, -0.06), 0.022, 0.036, 0.42, Color("#885D3E"), Vector3(-8.0, 0.0, 28.0), 8)
			for fx in [-0.66, -0.22, 0.24, 0.66]:
				_add_m7_sphere_scaled(root, Vector3(fx, 0.64, -0.20), 0.11, Vector3(1.2, 0.65, 1.0), moss_c if fx < 0.0 else moss_hi)
				_add_m7_sphere_scaled(root, Vector3(fx, 0.71, -0.18), 0.042, Vector3.ONE, Color("#F4B2C2") if fx > 0.0 else Color("#F6D468"))
			# Architectural sage-green timber & brass greenhouse frame + pitched gable roof!
			var sage_frame := Color("#5F846E")
			for sx in [-0.88, 0.0, 0.88]:
				for sz in [-0.39, 0.39]:
					if sx == 0.0 and sz > 0.0:
						continue
					_add_m7_petal_box(root, Vector3(sx, 0.84, sz), Vector3(0.046, 0.64, 0.046), sage_frame)
			_add_m7_petal_box(root, Vector3(0.0, 1.16, 0.39), Vector3(1.82, 0.045, 0.048), sage_frame)
			_add_m7_petal_box(root, Vector3(0.0, 1.16, -0.39), Vector3(1.82, 0.045, 0.048), sage_frame)
			_add_m7_petal_box(root, Vector3(-0.88, 1.16, 0.0), Vector3(0.048, 0.045, 0.82), sage_frame)
			_add_m7_petal_box(root, Vector3(0.88, 1.16, 0.0), Vector3(0.048, 0.045, 0.82), sage_frame)
			# Pitched conservatory gable rafters + ornamental brass ridge crest + subtle warm strip
			for rx in [-0.88, 0.0, 0.88]:
				_add_m7_petal_box(root, Vector3(rx, 1.29, 0.195), Vector3(0.040, 0.040, 0.46), sage_frame, Vector3(-32.0, 0.0, 0.0))
				_add_m7_petal_box(root, Vector3(rx, 1.29, -0.195), Vector3(0.040, 0.040, 0.46), sage_frame, Vector3(32.0, 0.0, 0.0))
			_add_m7_petal_box(root, Vector3(0.0, 1.42, 0.0), Vector3(1.84, 0.052, 0.056), brass_c, Vector3.ZERO, Color(0.88, 0.72, 0.35, 0.0), 0.0, 0.45)
			_add_m7_petal_box(root, Vector3(0.0, 1.375, 0.0), Vector3(1.44, 0.022, 0.042), strip_col, Vector3.ZERO, strip_col, strip_em)
			SeasonalForgeScript.merge_static_primitives(root, "TerrariumConservatoryFrame", false)
			# Translucent glass walls + pitched skylight panes (TRANSPARENCY_ALPHA, roughness <= 0.25)
			_add_glass_box(root, Vector3(0.0, 0.84, 0.390), Vector3(1.72, 0.62, 0.012), glass_clear, Vector3.ZERO, 0.15, "GlassFront")
			_add_glass_box(root, Vector3(0.0, 0.84, -0.390), Vector3(1.72, 0.62, 0.012), glass_clear, Vector3.ZERO, 0.15, "GlassBack")
			_add_glass_box(root, Vector3(-0.880, 0.84, 0.0), Vector3(0.012, 0.62, 0.74), glass_clear, Vector3.ZERO, 0.15, "GlassLeft")
			_add_glass_box(root, Vector3(0.880, 0.84, 0.0), Vector3(0.012, 0.62, 0.74), glass_clear, Vector3.ZERO, 0.15, "GlassRight")
			_add_glass_box(root, Vector3(0.0, 1.29, 0.195), Vector3(1.72, 0.012, 0.44), glass_clear, Vector3(-32.0, 0.0, 0.0), 0.14, "GlassRoofFront")
			_add_glass_box(root, Vector3(0.0, 1.29, -0.195), Vector3(1.72, 0.012, 0.44), glass_clear, Vector3(32.0, 0.0, 0.0), 0.14, "GlassRoofBack")
			_attach_habitat_critter_bounds(root, item_id, "terrarium", 6)

		_:
			# furn_outdoor_koi_basin (4x4 carved travertine/granite koi pond basin ~1.86m x 1.86m x 0.48m H)
			# Outer stepped ashlar stone basin walls framing a deep recessed water pool
			_add_m7_petal_box(root, Vector3(0.0, 0.06, 0.0), Vector3(1.86, 0.12, 1.86), stone_dark)
			_add_m7_petal_box(root, Vector3(0.0, 0.12, 0.0), Vector3(1.50, 0.05, 1.50), Color("#6E7A74"))
			# 4 carved coping stone walls + warm overhanging travertine coping slabs
			_add_m7_petal_box(root, Vector3(0.0, 0.27, 0.81), Vector3(1.82, 0.34, 0.22), stone_mid)
			_add_m7_petal_box(root, Vector3(0.0, 0.27, -0.81), Vector3(1.82, 0.34, 0.22), stone_mid)
			_add_m7_petal_box(root, Vector3(-0.81, 0.27, 0.0), Vector3(0.22, 0.34, 1.44), stone_mid)
			_add_m7_petal_box(root, Vector3(0.81, 0.27, 0.0), Vector3(0.22, 0.34, 1.44), stone_mid)
			_add_m7_petal_box(root, Vector3(0.0, 0.46, 0.81), Vector3(1.90, 0.075, 0.28), stone_light)
			_add_m7_petal_box(root, Vector3(0.0, 0.46, -0.81), Vector3(1.90, 0.075, 0.28), stone_light)
			_add_m7_petal_box(root, Vector3(-0.81, 0.46, 0.0), Vector3(0.28, 0.075, 1.38), stone_light)
			_add_m7_petal_box(root, Vector3(0.81, 0.46, 0.0), Vector3(0.28, 0.075, 1.38), stone_light)
			# Submerged river pebbles + corner mossy boulders
			for pb in [
				[Vector3(-0.34, 0.15, 0.24), Vector3(1.2, 0.55, 1.0), stone_light],
				[Vector3(0.28, 0.15, -0.22), Vector3(1.1, 0.5, 1.2), Color("#C2AE8C")],
				[Vector3(0.14, 0.15, 0.36), Vector3(1.0, 0.48, 0.9), stone_mid],
				[Vector3(-0.22, 0.15, -0.34), Vector3(1.3, 0.55, 1.0), stone_light],
			]:
				_add_m7_sphere_scaled(root, pb[0] as Vector3, 0.10, pb[1] as Vector3, pb[2] as Color)
			_add_m7_sphere_scaled(root, Vector3(-0.66, 0.54, -0.66), 0.19, Vector3(1.15, 0.85, 1.10), stone_dark)
			_add_m7_sphere_scaled(root, Vector3(-0.64, 0.65, -0.64), 0.13, Vector3(1.10, 0.45, 1.05), moss_c)
			# Bamboo kakehi water spout perched at back-left corner
			var bamboo_c := Color("#88A85E")
			var bamboo_dk := Color("#668446")
			_add_m7_cyl(root, Vector3(-0.68, 0.68, -0.68), 0.042, 0.048, 0.44, bamboo_dk, Vector3.ZERO, 10)
			_add_m7_cyl(root, Vector3(-0.56, 0.72, -0.56), 0.036, 0.040, 0.40, bamboo_c, Vector3(58.0, 45.0, 0.0), 10)
			# Miniature stone courtyard garden lantern on rear-right corner (warm emissive paper window)
			_add_m7_cyl(root, Vector3(0.76, 0.56, -0.76), 0.065, 0.085, 0.16, stone_mid, Vector3.ZERO, 8)
			_add_m7_petal_box(root, Vector3(0.76, 0.70, -0.76), Vector3(0.16, 0.14, 0.16), strip_col, Vector3.ZERO, strip_col, 0.52 if light_on else 0.0)
			_add_m7_cyl(root, Vector3(0.76, 0.82, -0.76), 0.04, 0.18, 0.12, stone_light, Vector3.ZERO, 6)
			# Floating emerald lily pads & soft blush lotus blossom on water plane!
			_add_m7_cyl(root, Vector3(-0.36, 0.415, 0.34), 0.16, 0.16, 0.018, moss_c, Vector3.ZERO, 12)
			_add_m7_cyl(root, Vector3(-0.18, 0.415, 0.44), 0.11, 0.11, 0.018, moss_hi, Vector3.ZERO, 12)
			_add_m7_cyl(root, Vector3(0.38, 0.415, -0.30), 0.14, 0.14, 0.018, moss_c, Vector3.ZERO, 12)
			_add_m7_sphere_scaled(root, Vector3(-0.35, 0.455, 0.34), 0.068, Vector3(1.15, 0.72, 1.15), Color("#F6B4C4"))
			_add_m7_sphere_scaled(root, Vector3(-0.35, 0.482, 0.34), 0.032, Vector3.ONE, Color("#F6D668"))
			SeasonalForgeScript.merge_static_primitives(root, "KoiBasinStoneMesh", false)
			# Translucent crystal-aqua water sheet + thin trickling bamboo spout stream (TRANSPARENCY_ALPHA, roughness <= 0.25)
			_add_glass_box(root, Vector3(0.0, 0.402, 0.0), Vector3(1.44, 0.018, 1.44), Color(0.46, 0.78, 0.86, 0.38), Vector3.ZERO, 0.10, "KoiWaterSurface")
			_add_glass_cyl(root, Vector3(-0.42, 0.50, -0.42), 0.018, 0.024, 0.22, Color(0.76, 0.94, 0.98, 0.46), 8, 0.12, "BambooWaterStream")
			_attach_habitat_critter_bounds(root, item_id, "koi_basin", 4)


static func _try_build_g6_regional_dish(root: Node3D, item_id: String) -> bool:
	## G6 10 Regional & Floral Dishes (stylized porcelain plates/bowls/steaming teapots, warm palette, zero pure black!).
	var porc_w := Color("#FAF6EE")
	var porc_warm := Color("#F4ECDC")
	var gold_rim := Color("#E8C058")
	var herb_g := Color("#5CA654")
	var oak_tray := Color("#B88454")
	match item_id:
		"dish_kelp_dashi":
			# Warm celadon-banded stoneware soup bowl + golden dashi broth + folded kombu kelp + silken tofu + scallions + steam!
			_add_m7_cyl(root, Vector3(0.0, 0.032, 0.0), 0.13, 0.12, 0.055, Color("#5B887C"), Vector3.ZERO, 14)
			_add_m7_cyl(root, Vector3(0.0, 0.125, 0.0), 0.25, 0.15, 0.16, porc_warm, Vector3.ZERO, 16)
			_add_m7_cyl(root, Vector3(0.0, 0.195, 0.0), 0.256, 0.250, 0.026, Color("#5B887C"), Vector3.ZERO, 16)
			_add_m7_cyl(root, Vector3(0.0, 0.188, 0.0), 0.225, 0.225, 0.022, Color("#DCA64C"), Vector3.ZERO, 14)
			_add_m7_petal_box(root, Vector3(-0.05, 0.206, -0.02), Vector3(0.20, 0.026, 0.11), Color("#3E6A4C"), Vector3(0.0, 22.0, 0.0))
			_add_m7_petal_box(root, Vector3(0.07, 0.214, 0.05), Vector3(0.075, 0.042, 0.075), porc_w, Vector3(0.0, -14.0, 0.0))
			_add_m7_petal_box(root, Vector3(0.08, 0.210, -0.06), Vector3(0.065, 0.036, 0.065), porc_w, Vector3(0.0, 18.0, 0.0))
			for sp_p in [Vector3(-0.04, 0.216, 0.09), Vector3(0.02, 0.216, 0.11), Vector3(-0.10, 0.214, 0.05)]:
				_add_m7_cyl(root, sp_p, 0.024, 0.024, 0.016, herb_g, Vector3.ZERO, 8)
			_add_m7_petal_box(root, Vector3(0.20, 0.225, 0.04), Vector3(0.18, 0.018, 0.038), Color("#8B5A3C"), Vector3(0.0, -24.0, 22.0))
			_attach_coffee_steam_quads(root, Vector3(0.0, 0.34, 0.0), 0.86)
			return true

		"dish_sea_grape_salad":
			# Turquoise-rimmed white porcelain salad bowl + glistening jade sea-grape clusters + cherry tomato + citrus + dressing cup!
			_add_m7_cyl(root, Vector3(0.0, 0.055, 0.0), 0.27, 0.19, 0.095, porc_w, Vector3.ZERO, 16)
			_add_m7_cyl(root, Vector3(0.0, 0.102, 0.0), 0.276, 0.270, 0.020, Color("#56A6B4"), Vector3.ZERO, 16)
			_add_m7_cyl(root, Vector3(0.0, 0.096, 0.0), 0.23, 0.23, 0.020, Color("#8CC87E"), Vector3.ZERO, 14)
			for sg_p in [
				Vector3(-0.09, 0.145, 0.03), Vector3(-0.04, 0.165, -0.02), Vector3(0.02, 0.155, 0.06),
				Vector3(-0.12, 0.132, -0.05), Vector3(0.06, 0.148, -0.06), Vector3(-0.02, 0.175, 0.02),
				Vector3(0.10, 0.136, 0.02), Vector3(-0.07, 0.142, 0.10),
			]:
				_add_m7_sphere_scaled(root, sg_p, 0.046, Vector3(1.05, 0.88, 1.05), Color("#58A662") if sg_p.x < 0.0 else Color("#78C47A"))
			_add_m7_sphere_scaled(root, Vector3(0.11, 0.148, 0.09), 0.048, Vector3(1.05, 0.78, 1.05), Color("#E45E52"))
			_add_m7_sphere_scaled(root, Vector3(-0.12, 0.145, -0.09), 0.046, Vector3(1.05, 0.78, 1.05), Color("#E45E52"))
			_add_m7_cyl(root, Vector3(0.11, 0.155, -0.07), 0.052, 0.052, 0.020, Color("#F4C852"), Vector3(18.0, 0.0, -24.0), 10)
			_add_m7_cyl(root, Vector3(0.24, 0.055, 0.18), 0.062, 0.048, 0.065, porc_w, Vector3.ZERO, 12)
			_add_m7_cyl(root, Vector3(0.24, 0.088, 0.18), 0.048, 0.048, 0.014, Color("#D48446"), Vector3.ZERO, 10)
			return true

		"dish_lake_lotus_stew":
			# Cozy terracotta clay donabe pot on cedar trivet + rich chestnut broth + pierced lotus root slices + carrot + steam!
			_add_m7_cyl(root, Vector3(0.0, 0.018, 0.0), 0.24, 0.24, 0.032, Color("#9C6B42"), Vector3.ZERO, 14)
			_add_m7_cyl(root, Vector3(0.0, 0.115, 0.0), 0.26, 0.22, 0.17, Color("#B8684A"), Vector3.ZERO, 16)
			_add_m7_cyl(root, Vector3(0.0, 0.200, 0.0), 0.27, 0.26, 0.028, Color("#964E38"), Vector3.ZERO, 16)
			for hx in [-0.28, 0.28]:
				_add_m7_petal_box(root, Vector3(hx, 0.165, 0.0), Vector3(0.08, 0.042, 0.11), Color("#8E4A36"))
			_add_m7_cyl(root, Vector3(0.0, 0.194, 0.0), 0.23, 0.23, 0.022, Color("#C67C44"), Vector3.ZERO, 14)
			# Sculpted pierced ivory lotus root slices!
			for lr_p in [Vector3(-0.07, 0.215, 0.04), Vector3(0.08, 0.218, -0.04)]:
				_add_m7_cyl(root, lr_p, 0.075, 0.075, 0.024, Color("#F4E6CE"), Vector3(8.0, 0.0, -10.0), 12)
				for hi in range(5):
					var ha := float(hi) * TAU / 5.0
					_add_m7_cyl(root, lr_p + Vector3(cos(ha) * 0.036, 0.012, sin(ha) * 0.036), 0.012, 0.012, 0.010, Color("#8E5E3E"), Vector3.ZERO, 6)
			_add_m7_cyl(root, Vector3(0.09, 0.214, 0.08), 0.048, 0.048, 0.022, Color("#EC843C"), Vector3.ZERO, 10)
			_add_m7_petal_box(root, Vector3(-0.06, 0.222, -0.09), Vector3(0.09, 0.020, 0.055), herb_g, Vector3(0.0, 26.0, 10.0))
			_attach_coffee_steam_quads(root, Vector3(0.0, 0.36, 0.0), 0.88)
			return true

		"dish_chanterelle_risotto":
			# Wide cream porcelain plate with gold inner ring + saffron creamy risotto + golden chanterelle mushrooms + thyme + steam!
			_add_m7_cyl(root, Vector3(0.0, 0.030, 0.0), 0.30, 0.22, 0.054, porc_w, Vector3.ZERO, 16)
			_add_m7_cyl(root, Vector3(0.0, 0.056, 0.0), 0.25, 0.25, 0.014, gold_rim, Vector3.ZERO, 16)
			_add_m7_sphere_scaled(root, Vector3(0.0, 0.102, 0.0), 0.21, Vector3(1.05, 0.42, 1.05), Color("#F2D684"))
			# Golden fluted chanterelle mushrooms nestled into the risotto
			for mp in [
				[Vector3(-0.08, 0.165, 0.04), Vector3(12.0, 18.0, 16.0), Color("#E69B38")],
				[Vector3(0.08, 0.170, -0.03), Vector3(-10.0, -22.0, -14.0), Color("#F2B84E")],
				[Vector3(0.01, 0.180, 0.08), Vector3(8.0, 32.0, -8.0), Color("#E29436")],
			]:
				_add_m7_cyl(root, mp[0] as Vector3, 0.064, 0.024, 0.068, mp[2] as Color, mp[1] as Vector3, 10)
			_add_m7_petal_box(root, Vector3(-0.02, 0.195, -0.04), Vector3(0.09, 0.016, 0.045), Color("#FCF8EE"), Vector3(12.0, 24.0, 8.0))
			_add_m7_petal_box(root, Vector3(0.04, 0.200, 0.02), Vector3(0.09, 0.018, 0.040), herb_g, Vector3(0.0, -28.0, 12.0))
			_attach_coffee_steam_quads(root, Vector3(0.0, 0.33, 0.0), 0.84)
			return true

		"dish_berry_coconut_parfait":
			# Tall footed parfait goblet + granola / coconut / ruby-berry layers + whipped cream swirl + wild berries + coconut chip!
			_add_m7_cyl(root, Vector3(0.0, 0.018, 0.0), 0.14, 0.14, 0.026, gold_rim, Vector3.ZERO, 14, 0.42)
			_add_m7_cyl(root, Vector3(0.0, 0.075, 0.0), 0.036, 0.095, 0.10, Color("#DCEEF4"), Vector3.ZERO, 12)
			_add_m7_cyl(root, Vector3(0.0, 0.165, 0.0), 0.112, 0.084, 0.095, Color("#C68E4E"), Vector3.ZERO, 14)
			_add_m7_cyl(root, Vector3(0.0, 0.245, 0.0), 0.132, 0.112, 0.078, porc_w, Vector3.ZERO, 14)
			_add_m7_cyl(root, Vector3(0.0, 0.312, 0.0), 0.145, 0.132, 0.065, Color("#C64A66"), Vector3.ZERO, 14)
			_add_m7_sphere_scaled(root, Vector3(0.0, 0.375, 0.0), 0.125, Vector3(1.0, 0.72, 1.0), Color("#FFFDF6"))
			_add_m7_sphere_scaled(root, Vector3(0.0, 0.448, 0.0), 0.074, Vector3(0.95, 0.85, 0.95), Color("#FFFDF6"))
			# Plump crimson & blueberry wild berries + crisp white coconut shard + mint leaf
			_add_m7_sphere_scaled(root, Vector3(-0.075, 0.398, 0.065), 0.044, Vector3.ONE, Color("#D84E5A"))
			_add_m7_sphere_scaled(root, Vector3(0.075, 0.395, 0.055), 0.040, Vector3.ONE, Color("#5C4C8A"))
			_add_m7_sphere_scaled(root, Vector3(0.0, 0.502, 0.015), 0.042, Vector3.ONE, Color("#D84E5A"))
			_add_m7_petal_box(root, Vector3(-0.055, 0.468, -0.045), Vector3(0.095, 0.075, 0.022), porc_warm, Vector3(-16.0, 22.0, -24.0))
			_add_m7_petal_box(root, Vector3(0.065, 0.455, -0.025), Vector3(0.085, 0.020, 0.048), herb_g, Vector3(14.0, -18.0, 26.0))
			return true

		"dish_pumpkin_gnocchi":
			# Oval sage-trimmed ceramic gratin dish + plump golden pumpkin gnocchi pillows + browned butter + crispy sage + steam!
			_add_m7_sphere_scaled(root, Vector3(0.0, 0.068, 0.0), 0.24, Vector3(1.26, 0.38, 0.94), porc_warm)
			_add_m7_sphere_scaled(root, Vector3(0.0, 0.095, 0.0), 0.23, Vector3(1.28, 0.14, 0.96), Color("#7CA278"))
			_add_m7_sphere_scaled(root, Vector3(0.0, 0.105, 0.0), 0.20, Vector3(1.18, 0.16, 0.86), Color("#D89A3E"))
			for gp in [
				[Vector3(-0.11, 0.148, 0.04), Vector3(0.0, 24.0, 8.0), Color("#EC9238")],
				[Vector3(0.02, 0.162, 0.02), Vector3(0.0, -18.0, -6.0), Color("#F4AA4A")],
				[Vector3(0.12, 0.146, -0.02), Vector3(0.0, 32.0, 10.0), Color("#EC9238")],
				[Vector3(-0.04, 0.148, -0.08), Vector3(0.0, -28.0, 6.0), Color("#F09E40")],
				[Vector3(0.06, 0.146, 0.10), Vector3(0.0, 14.0, -8.0), Color("#E68834")],
			]:
				_add_m7_sphere_scaled(root, gp[0] as Vector3, 0.056, Vector3(1.28, 0.72, 0.82), gp[2] as Color, gp[1] as Vector3)
			_add_m7_petal_box(root, Vector3(-0.03, 0.192, 0.04), Vector3(0.095, 0.018, 0.048), Color("#568A4C"), Vector3(10.0, 22.0, -14.0))
			_add_m7_petal_box(root, Vector3(0.08, 0.188, -0.05), Vector3(0.085, 0.018, 0.042), Color("#629656"), Vector3(-8.0, -32.0, 12.0))
			_attach_coffee_steam_quads(root, Vector3(0.0, 0.34, 0.0), 0.85)
			return true

		"dish_rose_floral_tea", "dish_mum_herbal_tea", "dish_hyacinth_bloom_tea":
			# Steaming stylized porcelain floral teapot & matching teacup set on warm wooden/porcelain tray!
			var is_rose := (item_id == "dish_rose_floral_tea")
			var is_mum := (item_id == "dish_mum_herbal_tea")
			var pot_c := Color("#F2B8C2") if is_rose else (Color("#8AB298") if is_mum else Color("#BEB2DA"))
			var tea_c := Color("#D46468") if is_rose else (Color("#F2C854") if is_mum else Color("#8682C8"))
			var petal_c := Color("#E86E7E") if is_rose else (Color("#F6D866") if is_mum else Color("#A494DA"))
			var tray_c := oak_tray if is_rose else (Color("#CFA062") if is_mum else porc_warm)
			# Tea tray base
			_add_m7_petal_box(root, Vector3(0.0, 0.022, 0.0), Vector3(0.58, 0.042, 0.40), tray_c)
			_add_m7_petal_box(root, Vector3(0.0, 0.044, 0.0), Vector3(0.52, 0.014, 0.34), tray_c.lightened(0.10))
			# Plump glazed porcelain teapot at left (-0.11, y, -0.02)
			_add_m7_sphere_scaled(root, Vector3(-0.11, 0.165, -0.02), 0.135, Vector3(1.06, 0.88, 1.06), pot_c)
			_add_m7_cyl(root, Vector3(-0.11, 0.275, -0.02), 0.072, 0.088, 0.042, porc_w, Vector3.ZERO, 12)
			_add_m7_sphere_scaled(root, Vector3(-0.11, 0.312, -0.02), 0.030, Vector3.ONE, gold_rim, Vector3.ZERO, Color(0.9, 0.75, 0.35, 0.0), 0.0, 0.42)
			# Teapot spout (+X) & handle (-X)
			_add_m7_cyl(root, Vector3(0.035, 0.185, -0.02), 0.022, 0.036, 0.13, porc_w if not is_mum else pot_c, Vector3(0.0, 0.0, -56.0), 8)
			if is_mum:
				# Side cedar kyusu handle
				_add_m7_cyl(root, Vector3(-0.24, 0.175, -0.02), 0.022, 0.026, 0.15, Color("#96643C"), Vector3(0.0, 0.0, 76.0), 8)
			else:
				_add_m7_petal_box(root, Vector3(-0.265, 0.175, -0.02), Vector3(0.075, 0.125, 0.032), porc_w)
			# Matching porcelain saucer & steaming teacup at right (+0.16, y, +0.05)
			_add_m7_cyl(root, Vector3(0.16, 0.058, 0.05), 0.105, 0.078, 0.022, porc_w, Vector3.ZERO, 14)
			_add_m7_cyl(root, Vector3(0.16, 0.115, 0.05), 0.078, 0.058, 0.095, pot_c, Vector3.ZERO, 14)
			_add_m7_cyl(root, Vector3(0.16, 0.158, 0.05), 0.068, 0.068, 0.016, tea_c, Vector3.ZERO, 12)
			_add_m7_cyl(root, Vector3(0.16, 0.166, 0.05), 0.080, 0.080, 0.010, gold_rim, Vector3.ZERO, 12, 0.40)
			# Delicate floral blossom garnish resting on tray!
			_add_m7_sphere_scaled(root, Vector3(0.14, 0.072, -0.10), 0.042, Vector3(1.15, 0.65, 1.15), petal_c)
			_add_m7_sphere_scaled(root, Vector3(0.19, 0.068, -0.08), 0.032, Vector3(1.1, 0.6, 1.1), petal_c.lightened(0.16))
			_attach_coffee_steam_quads(root, Vector3(0.14, 0.31, 0.04), 0.78)
			return true

		"dish_valley_surf_turf_pie":
			# Hearty rustic surf-and-turf pot pie in stoneware pie dish + golden lattice crust + fish pastry cutout emblem + steam!
			_add_m7_cyl(root, Vector3(0.0, 0.078, 0.0), 0.275, 0.215, 0.135, Color("#C67250"), Vector3.ZERO, 16)
			_add_m7_cyl(root, Vector3(0.0, 0.145, 0.0), 0.285, 0.278, 0.026, porc_warm, Vector3.ZERO, 16)
			# Savory rich braised filling peering through golden pastry vents
			_add_m7_cyl(root, Vector3(0.0, 0.146, 0.0), 0.245, 0.245, 0.024, Color("#B85842"), Vector3.ZERO, 14)
			# Golden crimped crust dome + criss-cross lattice strips
			_add_m7_sphere_scaled(root, Vector3(0.0, 0.162, 0.0), 0.235, Vector3(1.04, 0.28, 1.04), Color("#E2A44C"))
			for lx in [-0.11, 0.0, 0.11]:
				_add_m7_petal_box(root, Vector3(lx, 0.198, 0.0), Vector3(0.038, 0.024, 0.39), Color("#F2C268"))
				_add_m7_petal_box(root, Vector3(0.0, 0.204, lx), Vector3(0.39, 0.024, 0.038), Color("#EAB458"))
			# Cute golden butter-glazed fish pastry cutout & herb garnish on center top!
			_add_m7_sphere_scaled(root, Vector3(0.02, 0.228, 0.0), 0.056, Vector3(1.55, 0.42, 0.72), Color("#F6D278"))
			_add_m7_petal_box(root, Vector3(-0.085, 0.228, 0.0), Vector3(0.052, 0.022, 0.068), Color("#F6D278"), Vector3(0.0, 45.0, 0.0))
			_add_m7_petal_box(root, Vector3(0.11, 0.218, 0.08), Vector3(0.075, 0.018, 0.042), herb_g, Vector3(0.0, 24.0, 8.0))
			_attach_coffee_steam_quads(root, Vector3(0.0, 0.36, 0.0), 0.88)
			return true
	return false


static func _build_lake_creel(root: Node3D) -> void:
	## G7 Lake Creel (1x1 woven bamboo/wicker fishing basket, grounded at y=0, warm rattan palette!).
	var wicker_main := Color("#C99A5B")
	var wicker_hi := Color("#DFB474")
	var wicker_dk := Color("#A67740")
	var leather_c := Color("#7A4C32")
	var brass_c := Color("#EAC465")
	# Rounded woven rush base + tapered wicker basket body with proud horizontal weave ribs
	_add_m7_petal_box(root, Vector3(0.0, 0.025, 0.0), Vector3(0.42, 0.048, 0.30), wicker_dk)
	_add_m7_petal_box(root, Vector3(0.0, 0.195, 0.0), Vector3(0.44, 0.30, 0.32), wicker_main)
	for ry in [0.095, 0.165, 0.235, 0.305]:
		_add_m7_petal_box(root, Vector3(0.0, ry, 0.0), Vector3(0.465, 0.032, 0.345), wicker_hi if ry > 0.18 else wicker_dk)
	# Vertical bamboo corner staves
	for sx in [-0.215, 0.215]:
		for sz in [-0.155, 0.155]:
			_add_m7_cyl(root, Vector3(sx, 0.195, sz), 0.020, 0.020, 0.32, wicker_dk, Vector3.ZERO, 8)
	# Hinged woven lid with recessed dark-umber fish drop slot + front leather clasp & brass buckle
	_add_m7_petal_box(root, Vector3(0.0, 0.365, 0.0), Vector3(0.48, 0.058, 0.36), wicker_hi)
	_add_m7_petal_box(root, Vector3(0.0, 0.396, 0.0), Vector3(0.18, 0.016, 0.095), Color("#4E3628"))
	_add_m7_petal_box(root, Vector3(0.0, 0.295, 0.175), Vector3(0.075, 0.15, 0.028), leather_c)
	_add_m7_petal_box(root, Vector3(0.0, 0.255, 0.192), Vector3(0.068, 0.048, 0.018), brass_c, Vector3.ZERO, Color(0.92, 0.77, 0.4, 0.0), 0.0, 0.48)
	# Draped leather carry strap arched over left & right sides
	for sx in [-0.245, 0.245]:
		_add_m7_petal_box(root, Vector3(sx, 0.26, 0.0), Vector3(0.030, 0.22, 0.075), leather_c)
	_add_m7_cyl(root, Vector3(0.0, 0.425, -0.10), 0.018, 0.018, 0.48, leather_c, Vector3(0.0, 0.0, 90.0), 8)


static func _build_tour_snorkel_rack(root: Node3D) -> void:
	## G7 Coastal Wooden Wetsuit & Snorkel Stand for Ocean Mystery Tour docks!
	var drift_dk := Color("#8C6C50")
	var drift_mid := Color("#A88666")
	var drift_hi := Color("#C2A07E")
	var suit_teal := Color("#468FA8")
	var suit_navy := Color("#3B5E78")
	var cream_c := Color("#FAF4E6")
	var coral_c := Color("#E6725E")
	var ochre_c := Color("#F0C44E")
	# Sturdy sun-bleached driftwood A-frame stand + slatted lower flipper shelf
	for sx in [-0.46, 0.46]:
		_add_m7_petal_box(root, Vector3(sx, 0.045, 0.0), Vector3(0.12, 0.09, 0.54), drift_dk)
		_add_m7_petal_box(root, Vector3(sx, 0.78, -0.06), Vector3(0.085, 1.44, 0.095), drift_mid, Vector3(6.0, 0.0, 0.0))
		_add_m7_petal_box(root, Vector3(sx, 0.78, 0.06), Vector3(0.085, 1.44, 0.095), drift_mid, Vector3(-6.0, 0.0, 0.0))
	_add_m7_cyl(root, Vector3(0.0, 1.46, 0.0), 0.042, 0.042, 1.12, drift_hi, Vector3(0.0, 0.0, 90.0), 10)
	_add_m7_petal_box(root, Vector3(0.0, 0.24, 0.0), Vector3(0.96, 0.055, 0.40), drift_hi)
	# Left side: wooden coat hanger + coastal striped ocean-teal loaner wetsuit!
	_add_m7_cyl(root, Vector3(-0.20, 1.40, 0.0), 0.016, 0.016, 0.14, Color("#EAC465"), Vector3.ZERO, 8, 0.45)
	_add_m7_petal_box(root, Vector3(-0.20, 1.32, 0.0), Vector3(0.38, 0.042, 0.042), drift_hi)
	_add_m7_petal_box(root, Vector3(-0.20, 1.02, 0.0), Vector3(0.32, 0.54, 0.11), suit_teal)
	_add_m7_petal_box(root, Vector3(-0.39, 1.15, 0.0), Vector3(0.11, 0.26, 0.09), suit_navy, Vector3(0.0, 0.0, -14.0))
	_add_m7_petal_box(root, Vector3(-0.01, 1.15, 0.0), Vector3(0.11, 0.26, 0.09), suit_navy, Vector3(0.0, 0.0, 14.0))
	for sy in [1.14, 1.02, 0.90]:
		_add_m7_petal_box(root, Vector3(-0.20, sy, 0.0), Vector3(0.33, 0.046, 0.12), cream_c)
	_add_m7_petal_box(root, Vector3(-0.27, 0.68, 0.0), Vector3(0.13, 0.22, 0.10), suit_navy)
	_add_m7_petal_box(root, Vector3(-0.13, 0.68, 0.0), Vector3(0.13, 0.22, 0.10), suit_navy)
	# Right side: hanging coral diving mask & golden snorkel breathing tube!
	_add_m7_petal_box(root, Vector3(0.24, 1.14, 0.03), Vector3(0.24, 0.14, 0.075), coral_c)
	_add_m7_cyl(root, Vector3(0.38, 1.24, 0.03), 0.022, 0.024, 0.42, ochre_c, Vector3(0.0, 0.0, -8.0), 8)
	_add_m7_cyl(root, Vector3(0.39, 1.44, 0.03), 0.026, 0.024, 0.06, coral_c, Vector3.ZERO, 8)
	_add_m7_petal_box(root, Vector3(0.31, 1.04, 0.03), Vector3(0.14, 0.045, 0.045), ochre_c)
	# Lower slatted shelf: pair of teal swim flippers + rolled cream beach towel!
	for fx_v in [-0.26, -0.06]:
		var fx: float = float(fx_v)
		_add_m7_petal_box(root, Vector3(fx, 0.295, 0.04), Vector3(0.14, 0.045, 0.30), suit_teal, Vector3(0.0, 10.0 * signf(fx + 0.16), 0.0))
		_add_m7_petal_box(root, Vector3(fx, 0.320, -0.07), Vector3(0.11, 0.065, 0.10), suit_navy)
	_add_m7_cyl(root, Vector3(0.24, 0.34, 0.0), 0.078, 0.078, 0.34, cream_c, Vector3(0.0, 0.0, 90.0), 12)
	_add_m7_cyl(root, Vector3(0.24, 0.34, 0.0), 0.081, 0.081, 0.075, coral_c, Vector3(0.0, 0.0, 90.0), 12)
	# Translucent sky-blue dive mask glass lens (TRANSPARENCY_ALPHA, roughness <= 0.25)
	_add_glass_box(root, Vector3(0.24, 1.14, 0.072), Vector3(0.19, 0.095, 0.016), Color(0.68, 0.90, 0.98, 0.42), Vector3.ZERO, 0.14, "MaskGlassLens")


static func _build_gallery_plinth(root: Node3D) -> void:
	## G10 Gallery Plinth (2x2 ash/travertine museum pedestal with named "ExhibitAnchor" at top surface y=0.86!).
	var trav_base := Color("#C8BEA8")
	var trav_mid := Color("#DFD6C4")
	var trav_hi := Color("#EDE5D6")
	var ash_shadow := Color("#7C7468")
	var ash_trim := Color("#B8AD98")
	var velvet_pad := Color("#F4ECE0")
	var brass_c := Color("#E4BE5E")
	# Stepped warm travertine base + recessed shadow reveal
	_add_m7_petal_box(root, Vector3(0.0, 0.050, 0.0), Vector3(0.88, 0.10, 0.88), trav_base)
	_add_m7_petal_box(root, Vector3(0.0, 0.125, 0.0), Vector3(0.72, 0.05, 0.72), ash_shadow)
	# Fluted pale-ash & travertine gallery column body + subtle vertical corner pilasters
	_add_m7_petal_box(root, Vector3(0.0, 0.455, 0.0), Vector3(0.76, 0.61, 0.76), trav_mid)
	for sx in [-0.365, 0.365]:
		for sz in [-0.365, 0.365]:
			_add_m7_petal_box(root, Vector3(sx, 0.455, sz), Vector3(0.075, 0.60, 0.075), trav_hi)
	for sy in [0.175, 0.735]:
		_add_m7_petal_box(root, Vector3(0.0, sy, 0.0), Vector3(0.80, 0.036, 0.80), ash_trim)
	# Overhanging honed travertine top cap + brushed-brass inlay collar + warm linen exhibit pad (top at y=0.86)
	_add_m7_petal_box(root, Vector3(0.0, 0.798, 0.0), Vector3(0.86, 0.088, 0.86), trav_hi)
	_add_m7_petal_box(root, Vector3(0.0, 0.846, 0.0), Vector3(0.72, 0.016, 0.72), brass_c, Vector3.ZERO, Color(0.89, 0.75, 0.37, 0.0), 0.0, 0.48)
	_add_m7_petal_box(root, Vector3(0.0, 0.850, 0.0), Vector3(0.68, 0.020, 0.68), velvet_pad)
	# Front (+Z) brushed-brass museum placard bezel & ivory exhibition title card
	_add_m7_petal_box(root, Vector3(0.0, 0.64, 0.392), Vector3(0.32, 0.13, 0.024), brass_c, Vector3(-10.0, 0.0, 0.0), Color(0.89, 0.75, 0.37, 0.0), 0.0, 0.48)
	_add_m7_petal_box(root, Vector3(0.0, 0.64, 0.406), Vector3(0.27, 0.095, 0.010), Color("#FAF4E6"), Vector3(-10.0, 0.0, 0.0))
	SeasonalForgeScript.merge_static_primitives(root, "GalleryPlinthMesh", false)
	# Named Marker3D child at exact top surface center so Wave-2 mounts exhibited artwork cleanly!
	var anchor := Marker3D.new()
	anchor.name = "ExhibitAnchor"
	anchor.position = GALLERY_PLINTH_EXHIBIT_OFFSET
	root.add_child(anchor)
	root.set_meta("exhibit_anchor", anchor)
	root.set_meta("exhibit_surface_y", GALLERY_PLINTH_EXHIBIT_OFFSET.y)
	root.set_meta("is_gallery_plinth", true)
