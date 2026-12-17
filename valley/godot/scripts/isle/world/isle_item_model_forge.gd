extends RefCounted
class_name IsleItemModelForge
## Unified procedural 3D item model factory for MaiValley ACNH.
## Builds unmistakable, sculpted 3D low-poly models for EVERY item ID (fruits, gatherables,
## minerals, 6 distinct seashells, Bell bags, camping gear, 8 distinct tools, furniture, critters).
## Shared identically by BOTH IsleWorldProps (live 3D world) AND IsleItemThumbBaker (real 3D pocket icons!).

const IsleContentDBScript = preload("res://scripts/isle/core/isle_content_db.gd")
const IsleBugGeneratorScript = preload("res://scripts/isle/world/isle_bug_generator.gd")


static func build_item_model(item_id: String, db: IsleContentDBScript, catalog: ValleyCatalog = null) -> Node3D:
	var root := Node3D.new()
	root.name = "Model_%s" % item_id

	# 1. Dedicated sculpted 3D models by item ID (unmistakable silhouettes at 32x32 and in world!)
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

	if item_id.begins_with("tool_"):
		_build_tool(root, item_id)
		return root
	if item_id.begins_with("fish_"):
		_build_fish(root, item_id, db.get_fish(item_id) if db != null else {})
		return root
	if item_id.begins_with("bug_"):
		var bnode := IsleBugGeneratorScript.build_bug_node(db.get_bug(item_id) if db != null else {"id": item_id}, true)
		root.add_child(bnode)
		return root
	if item_id.begins_with("fossil_"):
		_build_assessed_fossil(root, item_id, db.get_fossil(item_id) if db != null else {})
		return root

	# 2. Catalog .glb / UGC furniture models (exact 3D furniture look!)
	if db != null and catalog != null:
		var bid := String(db.get_item(item_id).get("block_id", ""))
		if not bid.is_empty() and catalog.has_block(bid):
			var blk := catalog.get_block(bid)
			var inst: Node3D = null
			if catalog.is_ugc_procedural(bid):
				var pkg: Dictionary = UgcProceduralAssetBuilder.instantiate_ugc_node(catalog, blk, int(blk.get("default_seed", 101)), {}, {}, false)
				inst = pkg.get("node", null) as Node3D
			else:
				var packed := catalog.get_cached_glb_scene(bid)
				if packed != null:
					inst = packed.instantiate() as Node3D
			if inst != null:
				if not catalog.is_ugc_procedural(bid):
					ValleySceneLoader.bind_block_materials_with_catalog(catalog, inst, "clear", {}, false, false)
				root.add_child(inst)
				return root

	# 3. Bespoke procedural furniture fallbacks so every single item still shows real 3D form!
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
			var col := Color.html(String(db.get_item(item_id).get("color", "#D4A876"))) if db != null else Color("#D4A876")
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


static func _build_fish(root: Node3D, item_id: String, fdef: Dictionary) -> void:
	var c := Color.html(String(fdef.get("color", "#7CA4B4")))
	var belly := c.lightened(0.32)
	var fin := c.darkened(0.18)
	var shadow := int(fdef.get("shadow", 2))
	if item_id == "fish_frog":
		_add_sphere(root, Vector3(0.0, 0.20, 0.0), 0.24, c)
		_add_sphere(root, Vector3(-0.12, 0.38, 0.14), 0.08, Color("#EAE6D4"))
		_add_sphere(root, Vector3(0.12, 0.38, 0.14), 0.08, Color("#EAE6D4"))
		_add_box(root, Vector3(-0.22, 0.10, -0.10), Vector3(0.18, 0.10, 0.22), fin)
		_add_box(root, Vector3(0.22, 0.10, -0.10), Vector3(0.18, 0.10, 0.22), fin)
		return
	if item_id == "fish_crawfish":
		_add_box(root, Vector3(0.0, 0.18, 0.0), Vector3(0.56, 0.16, 0.22), c)
		_add_box(root, Vector3(0.34, 0.18, 0.14), Vector3(0.22, 0.10, 0.12), fin, Vector3(0.0, -0.3, 0.0))
		_add_box(root, Vector3(0.34, 0.18, -0.14), Vector3(0.22, 0.10, 0.12), fin, Vector3(0.0, 0.3, 0.0))
		return
	var len_x := 0.54 if shadow <= 2 else (0.68 if shadow <= 4 else 0.84)
	var h_y := 0.28 if shadow <= 3 else 0.34
	if item_id == "fish_oarfish":
		len_x = 0.92; h_y = 0.16
	# Graceful sculpted 3D fish: tapered oval torso + bright belly + forked V-tail + dorsal/pectoral fins + white-ring eye!
	var torso := MeshInstance3D.new()
	var sm := SphereMesh.new(); sm.radius = 0.24; sm.height = 0.48; sm.radial_segments = 12; sm.rings = 8
	torso.mesh = sm
	torso.position = Vector3(0.08, 0.28, 0.0)
	torso.scale = Vector3(len_x / 0.46, h_y / 0.44, 0.46)
	var mt := StandardMaterial3D.new()
	mt.albedo_color = Color(maxf(c.r, 0.16), maxf(c.g, 0.12), maxf(c.b, 0.12))
	mt.roughness = 0.80
	torso.material_override = mt
	root.add_child(torso)
	# Lighter curved belly stripe
	var b_mi := MeshInstance3D.new()
	b_mi.mesh = sm
	b_mi.position = Vector3(0.08, 0.22, 0.0)
	b_mi.scale = Vector3(len_x / 0.56, h_y / 0.72, 0.48)
	var mb := StandardMaterial3D.new()
	mb.albedo_color = Color(maxf(belly.r, 0.18), maxf(belly.g, 0.14), maxf(belly.b, 0.14))
	mb.roughness = 0.84
	b_mi.material_override = mb
	root.add_child(b_mi)
	# Forked upper & lower tail lobes (unmistakable fish silhouette!)
	var tail_x := 0.08 - len_x * 0.56
	_add_box(root, Vector3(tail_x, 0.36, 0.0), Vector3(0.24, 0.14, 0.06), fin, Vector3(0.0, 0.0, 0.48))
	_add_box(root, Vector3(tail_x, 0.20, 0.0), Vector3(0.24, 0.14, 0.06), fin, Vector3(0.0, 0.0, -0.48))
	# Side pectoral fins
	_add_box(root, Vector3(0.10, 0.24, 0.14), Vector3(0.18, 0.10, 0.05), fin, Vector3(0.35, -0.45, 0.0))
	_add_box(root, Vector3(0.10, 0.24, -0.14), Vector3(0.18, 0.10, 0.05), fin, Vector3(-0.35, 0.45, 0.0))
	if shadow == 7 or item_id == "fish_great_white_shark":
		_add_box(root, Vector3(0.04, 0.48, 0.0), Vector3(0.20, 0.26, 0.06), fin, Vector3(0.0, 0.0, 0.28))
	else:
		_add_box(root, Vector3(0.02, 0.43, 0.0), Vector3(len_x * 0.40, 0.14, 0.06), fin, Vector3(0.0, 0.0, 0.15))
	# Bright white-ringed pixel eyes on both sides
	_add_sphere(root, Vector3(0.08 + len_x * 0.32, 0.33, 0.10), 0.062, Color("#F8F4EA"))
	_add_sphere(root, Vector3(0.08 + len_x * 0.34, 0.33, 0.12), 0.036, Color("#2F2826"))
	_add_sphere(root, Vector3(0.08 + len_x * 0.32, 0.33, -0.10), 0.062, Color("#F8F4EA"))
	_add_sphere(root, Vector3(0.08 + len_x * 0.34, 0.33, -0.12), 0.036, Color("#2F2826"))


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
