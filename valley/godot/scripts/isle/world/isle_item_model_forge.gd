extends RefCounted
class_name IsleItemModelForge
## Unified procedural 3D item model factory for MaiValley ACNH.
## Builds unmistakable, sculpted 3D low-poly models for EVERY item ID (fruits, gatherables,
## minerals, 6 distinct seashells, Bell bags, camping gear, 8 distinct tools, furniture, critters).
## Shared identically by BOTH IsleWorldProps (live 3D world) AND IsleItemThumbBaker (real 3D pocket icons!).

const IsleContentDBScript = preload("res://scripts/isle/core/isle_content_db.gd")
const IsleBugGeneratorScript = preload("res://scripts/isle/world/isle_bug_generator.gd")
const ValleyPropForgeScript = preload("res://scripts/valley_prop_forge.gd")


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


static func instantiate_catalog_block(catalog: ValleyCatalog, bid: String, variant_override: String = "default") -> Node3D:
	if catalog == null or bid.is_empty() or not catalog.has_block(bid):
		return null
	var blk := catalog.get_block(bid)
	var use_var := variant_override.strip_edges()
	if use_var.is_empty():
		use_var = "default"
	var remap: Dictionary = catalog.resolve_variant_remap(bid, use_var) if catalog.has_method("resolve_variant_remap") else {}
	if remap.is_empty() and use_var != "default":
		remap = _palette_remap_for_custom_variant(use_var)
	var glass_mode := String(blk.get("glass_mode", "warm"))
	var inst: Node3D = null
	if catalog.is_ugc_procedural(bid):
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
	else:
		var packed := catalog.get_cached_glb_scene(bid)
		if packed != null:
			inst = packed.instantiate() as Node3D
	if inst != null and not catalog.is_ugc_procedural(bid):
		ValleySceneLoader.bind_block_materials_with_catalog(catalog, inst, glass_mode, remap, false, false)
	return inst


static func build_item_model(item_id: String, db: IsleContentDBScript, catalog: ValleyCatalog = null, variant_override: String = "", item_meta: Dictionary = {}) -> Node3D:
	var root := Node3D.new()
	root.name = "Model_%s" % item_id
	var idef: Dictionary = db.get_item(item_id) if db != null else {}

	# 1. ALL ACNH tools route through ValleyPropForge FIRST so 48x48 icons == exact 3D handheld tools!
	if item_id.begins_with("tool_") and catalog != null:
		var hpid := resolve_handheld_prop_id(item_id, db)
		if not hpid.is_empty():
			var paint_r := tool_paint_ramp_for_variant(variant_override)
			var prop_n := ValleyPropForgeScript.build_handheld_prop_node(catalog, hpid, "fabric_coral", 1, paint_r)
			if prop_n != null:
				prop_n.scale = Vector3.ONE
				root.add_child(prop_n)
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
				root.add_child(inst)
				return root

	# 3. Sculpted procedural 3D models ONLY for items without a dedicated block_catalog .glb!
	match item_id:
		"fruit_apple", "fruit_pear", "fruit_peach", "fruit_cherry", "fruit_orange", "fruit_coconut":
			_build_fruit(root, item_id)
			return root
		"tree_branch":
			_build_branch(root)
			return root
		"weed_clump":
			_build_weed(root)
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
		"bells_bag_1000", "bells_bag_10000", "bells_bag_99000":
			_build_bells_bag(root, item_id)
			return root
		"camp_tent_kit":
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
			_build_turnip(root, item_id == "turnip_spoiled")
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
		"seed_rose_red", "seed_tulip_yellow", "seed_cosmos_white", "sapling_hardwood", "sapling_cedar", "potted_tree":
			_build_seed_or_sapling(root, item_id, item_meta)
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

	# 4. Headless-safe fallback for any remaining furniture IDs
	match item_id:
		"furn_wooden_chair", "furn_camp_stool":
			_build_chair(root, Color("#C6945A") if item_id == "furn_wooden_chair" else Color("#D8BF92"))
		"furn_wooden_table", "furn_picnic_basket":
			_build_table_or_basket(root, item_id == "furn_picnic_basket")
		"furn_desk_lamp":
			_build_camp_lantern(root)
		"furn_potted_plant":
			_build_potted_plant(root)
		"furn_tea_set":
			_build_tea_set(root)
		"furn_bookshelf":
			_build_bookshelf(root)
		_:
			var col := Color.html(String(idef.get("color", "#D4A876"))) if not idef.is_empty() else Color("#D4A876")
			_add_box(root, Vector3(0.0, 0.25, 0.0), Vector3(0.50, 0.50, 0.50), col)
	return root


static func _build_fruit(root: Node3D, item_id: String) -> void:
	match item_id:
		"fruit_apple":
			_add_sphere(root, Vector3(0.0, 0.26, 0.0), 0.26, Color("#D9534B"))
			_add_box(root, Vector3(0.0, 0.54, 0.0), Vector3(0.07, 0.16, 0.07), Color("#6E4B32"))
			_add_box(root, Vector3(0.14, 0.54, 0.04), Vector3(0.20, 0.07, 0.12), Color("#6AAE4F"), Vector3(0.0, 0.2, 0.35))
		"fruit_pear":
			_add_sphere(root, Vector3(0.0, 0.22, 0.0), 0.24, Color("#B4CF5E"))
			_add_sphere(root, Vector3(0.0, 0.42, 0.0), 0.16, Color("#C6DC72"))
			_add_box(root, Vector3(0.0, 0.60, 0.0), Vector3(0.06, 0.14, 0.06), Color("#6E4B32"))
			_add_box(root, Vector3(0.12, 0.58, 0.0), Vector3(0.16, 0.06, 0.10), Color("#62A448"), Vector3(0.0, 0.0, 0.3))
		"fruit_peach":
			_add_sphere(root, Vector3(-0.06, 0.26, 0.0), 0.22, Color("#F49AA4"))
			_add_sphere(root, Vector3(0.06, 0.26, 0.0), 0.22, Color("#F9B4BC"))
			_add_box(root, Vector3(0.0, 0.50, 0.0), Vector3(0.18, 0.07, 0.12), Color("#6AB052"), Vector3(0.0, 0.3, 0.25))
		"fruit_cherry":
			_add_sphere(root, Vector3(-0.15, 0.18, 0.04), 0.16, Color("#CC3E4E"))
			_add_sphere(root, Vector3(0.15, 0.16, -0.04), 0.16, Color("#DF4E5E"))
			_add_box(root, Vector3(-0.08, 0.40, 0.02), Vector3(0.05, 0.34, 0.05), Color("#5E8C44"), Vector3(0.0, 0.0, -0.35))
			_add_box(root, Vector3(0.08, 0.38, -0.02), Vector3(0.05, 0.34, 0.05), Color("#5E8C44"), Vector3(0.0, 0.0, 0.35))
			_add_box(root, Vector3(0.14, 0.56, 0.0), Vector3(0.18, 0.07, 0.10), Color("#74B858"), Vector3(0.0, 0.0, 0.2))
		"fruit_orange":
			_add_sphere(root, Vector3(0.0, 0.26, 0.0), 0.26, Color("#EE9638"))
			_add_box(root, Vector3(0.0, 0.52, 0.0), Vector3(0.12, 0.06, 0.12), Color("#589242"))
			_add_box(root, Vector3(0.14, 0.54, 0.0), Vector3(0.18, 0.06, 0.10), Color("#6EB252"), Vector3(0.0, 0.2, 0.3))
		"fruit_coconut":
			_add_sphere(root, Vector3(0.0, 0.28, 0.0), 0.28, Color("#7A5236"))
			_add_sphere(root, Vector3(0.08, 0.36, 0.20), 0.05, Color("#3E2820"))
			_add_sphere(root, Vector3(-0.08, 0.36, 0.20), 0.05, Color("#3E2820"))
			_add_sphere(root, Vector3(0.0, 0.24, 0.22), 0.05, Color("#3E2820"))


static func _build_branch(root: Node3D) -> void:
	_add_box(root, Vector3(0.0, 0.16, 0.0), Vector3(0.84, 0.12, 0.12), Color("#94643E"), Vector3(0.0, 0.35, 0.18))
	_add_box(root, Vector3(0.16, 0.26, 0.12), Vector3(0.38, 0.09, 0.09), Color("#A8764C"), Vector3(0.0, -0.55, 0.42))
	_add_box(root, Vector3(-0.22, 0.22, -0.10), Vector3(0.28, 0.08, 0.08), Color("#805332"), Vector3(0.0, 0.9, 0.30))


static func _build_weed(root: Node3D) -> void:
	_add_box(root, Vector3(-0.14, 0.24, 0.06), Vector3(0.14, 0.46, 0.08), Color("#5B9848"), Vector3(0.0, 0.4, 0.28))
	_add_box(root, Vector3(0.14, 0.28, -0.04), Vector3(0.14, 0.54, 0.08), Color("#78B458"), Vector3(0.0, -0.3, -0.24))
	_add_box(root, Vector3(0.0, 0.22, 0.12), Vector3(0.15, 0.40, 0.08), Color("#4E863E"), Vector3(-0.22, 0.1, 0.0))
	_add_box(root, Vector3(0.0, 0.08, 0.0), Vector3(0.36, 0.12, 0.30), Color("#6AA24E"))


static func _build_wood_bundle(root: Node3D, item_id: String) -> void:
	var bark := Color("#D4A876") if item_id == "wood_soft" else (Color("#784C34") if item_id == "wood_hard" else Color("#B37C4A"))
	var core := Color("#F4E4C4") if item_id == "wood_soft" else (Color("#C89B6E") if item_id == "wood_hard" else Color("#E4C494"))
	for off in [Vector3(-0.15, 0.14, 0.0), Vector3(0.15, 0.14, 0.0), Vector3(0.0, 0.34, 0.0)]:
		_add_box(root, off, Vector3(0.24, 0.22, 0.68), bark)
		_add_box(root, off + Vector3(0.0, 0.0, 0.35), Vector3(0.18, 0.16, 0.04), core)
	_add_box(root, Vector3(0.0, 0.22, 0.0), Vector3(0.60, 0.42, 0.10), Color("#C49456"))


static func _build_mineral(root: Node3D, item_id: String) -> void:
	var col := Color("#8C8B88")
	var hi := Color("#AEACA8")
	match item_id:
		"clay":
			col = Color("#B87650"); hi = Color("#D4966E")
		"iron_nugget":
			col = Color("#58626E"); hi = Color("#8694A4")
		"gold_nugget":
			col = Color("#E6B846"); hi = Color("#FFF094")
	_add_box(root, Vector3(0.0, 0.22, 0.0), Vector3(0.56, 0.40, 0.50), col, Vector3(0.15, 0.35, 0.10))
	_add_box(root, Vector3(0.14, 0.36, 0.10), Vector3(0.32, 0.28, 0.30), hi, Vector3(-0.2, 0.6, 0.2))


static func _build_wasp_nest(root: Node3D) -> void:
	_add_sphere(root, Vector3(0.0, 0.34, 0.0), 0.28, Color("#CFA86E"))
	_add_sphere(root, Vector3(0.0, 0.16, 0.0), 0.20, Color("#B68C54"))
	_add_box(root, Vector3(0.0, 0.34, 0.0), Vector3(0.60, 0.08, 0.60), Color("#DFBE88"))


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


static func _build_bells_bag(root: Node3D, item_id: String) -> void:
	var sc := 1.0 if item_id == "bells_bag_1000" else (1.12 if item_id == "bells_bag_10000" else 1.24)
	_add_sphere(root, Vector3(0.0, 0.26 * sc, 0.0), 0.28 * sc, Color("#EAC24C"))
	_add_box(root, Vector3(0.0, 0.48 * sc, 0.0), Vector3(0.28 * sc, 0.10 * sc, 0.28 * sc), Color("#D8524A"))
	_add_box(root, Vector3(0.0, 0.60 * sc, 0.0), Vector3(0.32 * sc, 0.16 * sc, 0.24 * sc), Color("#F4D46E"))
	# Red star emblem on front
	_add_box(root, Vector3(0.0, 0.26 * sc, 0.26 * sc), Vector3(0.18 * sc, 0.18 * sc, 0.05 * sc), Color("#D8524A"), Vector3(0.0, 0.0, 0.785))


static func _build_tent_kit(root: Node3D) -> void:
	_add_box(root, Vector3(0.0, 0.24, 0.0), Vector3(0.68, 0.38, 0.44), Color("#E6C868"))
	_add_box(root, Vector3(-0.18, 0.24, 0.0), Vector3(0.08, 0.42, 0.48), Color("#7D513B"))
	_add_box(root, Vector3(0.18, 0.24, 0.0), Vector3(0.08, 0.42, 0.48), Color("#7D513B"))
	_add_box(root, Vector3(0.0, 0.46, 0.0), Vector3(0.26, 0.08, 0.12), Color("#6E4832"))


static func _build_camp_cot(root: Node3D) -> void:
	_add_box(root, Vector3(0.0, 0.28, 0.0), Vector3(0.74, 0.12, 0.44), Color("#86AA78"))
	_add_box(root, Vector3(-0.24, 0.36, 0.0), Vector3(0.20, 0.10, 0.34), Color("#F4ECE0"))
	for sx in [-0.28, 0.28]:
		_add_box(root, Vector3(sx, 0.14, 0.0), Vector3(0.08, 0.28, 0.40), Color("#7A6E62"))


static func _build_camp_lantern(root: Node3D) -> void:
	_add_box(root, Vector3(0.0, 0.10, 0.0), Vector3(0.38, 0.18, 0.38), Color("#C67C46"))
	_add_box(root, Vector3(0.0, 0.34, 0.0), Vector3(0.28, 0.32, 0.28), Color("#FFF0A6"))
	_add_box(root, Vector3(0.0, 0.54, 0.0), Vector3(0.42, 0.10, 0.42), Color("#B8683C"))
	_add_box(root, Vector3(0.0, 0.66, 0.0), Vector3(0.22, 0.14, 0.06), Color("#665A4E"))


static func _build_camp_radio(root: Node3D) -> void:
	_add_box(root, Vector3(0.0, 0.24, 0.0), Vector3(0.62, 0.40, 0.28), Color("#76B2AC"))
	_add_box(root, Vector3(-0.14, 0.24, 0.15), Vector3(0.22, 0.24, 0.04), Color("#4A4640"))
	_add_box(root, Vector3(0.16, 0.28, 0.15), Vector3(0.18, 0.12, 0.04), Color("#FAF4E6"))
	_add_box(root, Vector3(0.20, 0.56, 0.0), Vector3(0.04, 0.36, 0.04), Color("#8C8880"), Vector3(0.0, 0.0, -0.25))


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
			_add_box(root, Vector3(sx, 0.14, sz), Vector3(0.08, 0.28, 0.08), col.darkened(0.14))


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


static func _build_potted_plant(root: Node3D) -> void:
	_add_box(root, Vector3(0.0, 0.16, 0.0), Vector3(0.34, 0.32, 0.34), Color("#C67252"))
	_add_sphere(root, Vector3(0.0, 0.46, 0.0), 0.26, Color("#5AA05C"))
	_add_sphere(root, Vector3(0.14, 0.56, 0.08), 0.16, Color("#76BE6C"))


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
	_add_box(root, Vector3(0.0, 0.18, 0.0), Vector3(0.56, 0.24, 0.44), Color("#B4A492"))
	_add_box(root, Vector3(0.0, 0.30, 0.0), Vector3(0.46, 0.08, 0.36), Color("#8E7E6C"))
	_add_box(root, Vector3(0.0, 0.20, 0.22), Vector3(0.40, 0.06, 0.05), Color("#E6DCC8"))


static func _build_fish_bait(root: Node3D) -> void:
	_add_box(root, Vector3(0.0, 0.26, 0.0), Vector3(0.46, 0.48, 0.28), Color("#D2AE78"))
	_add_box(root, Vector3(0.0, 0.50, 0.0), Vector3(0.36, 0.10, 0.22), Color("#A47848"))
	_add_box(root, Vector3(0.0, 0.28, 0.15), Vector3(0.26, 0.14, 0.04), Color("#4E8AB4"))


static func _build_unassessed_fossil(root: Node3D) -> void:
	# Iconic ACNH sky-blue round fossil stone with cream spiral ammonite relief
	_add_sphere(root, Vector3(0.0, 0.28, 0.0), 0.32, Color("#5696C2"))
	_add_box(root, Vector3(0.0, 0.28, 0.28), Vector3(0.32, 0.32, 0.06), Color("#F2E8D4"), Vector3(0.0, 0.0, 0.35))
	_add_box(root, Vector3(0.04, 0.30, 0.31), Vector3(0.16, 0.16, 0.05), Color("#5696C2"))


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
	_add_box(root, Vector3(0.0, 0.44, 0.0), Vector3(0.76, 0.10, 0.46), Color("#C49058"))
	for sx in [-0.30, 0.30]:
		for sz in [-0.16, 0.16]:
			_add_box(root, Vector3(sx, 0.22, sz), Vector3(0.09, 0.44, 0.09), Color("#8E5E38"))
	_add_box(root, Vector3(-0.18, 0.54, 0.0), Vector3(0.24, 0.08, 0.12), Color("#6E7884"), Vector3(0.0, 0.4, 0.0))
	_add_box(root, Vector3(0.18, 0.56, -0.06), Vector3(0.22, 0.14, 0.18), Color("#D86B54"))


static func _build_stone_piece(root: Node3D, is_table: bool) -> void:
	if is_table:
		_add_box(root, Vector3(0.0, 0.42, 0.0), Vector3(0.72, 0.14, 0.72), Color("#989690"))
		_add_box(root, Vector3(0.0, 0.18, 0.0), Vector3(0.36, 0.36, 0.36), Color("#7A7874"))
	else:
		_add_box(root, Vector3(0.0, 0.20, 0.0), Vector3(0.46, 0.36, 0.46), Color("#94928C"))


static func _build_hay_bed(root: Node3D) -> void:
	_add_box(root, Vector3(0.0, 0.18, 0.0), Vector3(0.76, 0.28, 0.52), Color("#D6BA68"))
	_add_box(root, Vector3(-0.24, 0.34, 0.0), Vector3(0.20, 0.10, 0.40), Color("#E8D48C"))
	_add_box(root, Vector3(0.12, 0.24, 0.0), Vector3(0.42, 0.24, 0.54), Color("#B8984C"))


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


static func _build_turnip(root: Node3D, spoiled: bool) -> void:
	var body_c := Color("#6E5A46") if spoiled else Color("#F6F1E6")
	var leaf_c := Color("#544A3C") if spoiled else Color("#66B054")
	_add_sphere(root, Vector3(0.0, 0.24, 0.0), 0.26, body_c)
	_add_box(root, Vector3(-0.10, 0.52, 0.0), Vector3(0.14, 0.26, 0.10), leaf_c, Vector3(0.0, 0.2, 0.35))
	_add_box(root, Vector3(0.10, 0.52, 0.0), Vector3(0.14, 0.26, 0.10), leaf_c, Vector3(0.0, -0.2, -0.35))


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


static func _build_seed_or_sapling(root: Node3D, item_id: String, item_meta: Dictionary = {}) -> void:
	var tk := String(item_meta.get("tree_kind", ""))
	if item_id == "sapling_cedar" or (item_id == "potted_tree" and tk == "cedar_tree"):
		# Distinct 3-tier conical cedar pine sapling / uprooted tree in nursery burlap wrap!
		var sc := 1.18 if item_id == "potted_tree" else 1.0
		_add_box(root, Vector3(0.0, 0.13, 0.0), Vector3(0.36, 0.24, 0.36) * sc, Color("#8D6744"))
		_add_cyl(root, Vector3(0.0, 0.30, 0.0), 0.06 * sc, 0.05 * sc, 0.18 * sc, Color("#6D4A32"))
		_add_cyl(root, Vector3(0.0, 0.44, 0.0), 0.27 * sc, 0.09 * sc, 0.22 * sc, Color("#3B6E4A"))
		_add_cyl(root, Vector3(0.0, 0.60, 0.0), 0.20 * sc, 0.06 * sc, 0.20 * sc, Color("#467F54"))
		_add_cyl(root, Vector3(0.0, 0.74, 0.0), 0.13 * sc, 0.015, 0.18 * sc, Color("#569160"))
	elif item_id.begins_with("sapling_") or item_id == "potted_tree":
		# Round broadleaf sapling / uprooted whole tree in tied burlap rootball!
		var sc := 1.18 if item_id == "potted_tree" else 1.0
		_add_box(root, Vector3(0.0, 0.13, 0.0), Vector3(0.36, 0.24, 0.36) * sc, Color("#8D6744"))
		_add_cyl(root, Vector3(0.0, 0.32, 0.0), 0.06 * sc, 0.05 * sc, 0.20 * sc, Color("#7A5438"))
		_add_sphere(root, Vector3(0.0, 0.54, 0.0), 0.26 * sc, Color("#6EA854"))
		_add_sphere(root, Vector3(0.11, 0.62, 0.08), 0.14 * sc, Color("#88BE62"))
		if item_id == "potted_tree" and tk == "fruit_tree":
			_add_sphere(root, Vector3(-0.14, 0.56, 0.16), 0.075, Color("#D86058"))
			_add_sphere(root, Vector3(0.14, 0.52, 0.15), 0.075, Color("#D86058"))
	else:
		_add_box(root, Vector3(0.0, 0.28, 0.0), Vector3(0.46, 0.54, 0.14), Color("#F2E6CE"))
		var fc := Color("#D85858") if "rose" in item_id else (Color("#ECC44C") if "tulip" in item_id else Color("#FAF6EC"))
		_add_sphere(root, Vector3(0.0, 0.32, 0.09), 0.13, fc)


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


static func _add_box(parent: Node3D, pos: Vector3, sz: Vector3, col: Color, rot: Vector3 = Vector3.ZERO) -> void:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = sz
	mi.mesh = bm
	mi.position = pos
	mi.rotation = rot
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(maxf(col.r, 0.16), maxf(col.g, 0.12), maxf(col.b, 0.12))
	m.roughness = 0.85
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
