extends SceneTree
## Exercise the procedural template, actual workbench buttons, room mesh and history.

const Finishes = preload("res://scripts/valley_room_finishes.gd")
const Interior = preload("res://scripts/valley_interior_generator.gd")
var failures := 0
var checks := 0


func _initialize() -> void:
	call_deferred("_run")


func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		print("FAIL ", label)


func check_recipes() -> void:
	seed(217)
	var expected := randi()
	seed(217)
	var recipe := Finishes.generate(42)
	check(recipe == Finishes.generate(42) and recipe != Finishes.generate(43), "repeatable seed")
	check(randi() == expected, "local RNG")
	var template := {"room_spec": {"finishes": {"seed": 42, "motif": "flower"}}}
	var room := Interior.generate(template, {}, "bldg_bakery_2f", 8)
	recipe.motif = "flower"
	check(Finishes.read(room.room_spec) == recipe, "template overrides generated room")
	room.room_spec.finishes.seed = 55
	check(template.room_spec.finishes.seed == 42, "no shared recipe")
	for edit in [{"seed": INF}, {"seed": 0.25}, {"seed": true}, {"seed": 2147483648},
			{"paper": []}, {"motif": "unknown"}, {"theme": "oak_warm"}]:
		check(not Finishes.patch({}, edit).ok, "reject " + str(edit))
	check(Finishes.read({"finishes": {"seed": "bad", "dado": [], "paper": "wall_sky"}}) == {"paper":"wall_sky"}, "safe fallback")
	check(not Finishes.read(Finishes.patch({}, {"seed": 15, "dado": ""}).spec).has("dado"), "clear generated field")


func _run() -> void:
	check_recipes()
	var game = load("res://scenes/main.tscn").instantiate()
	game.set("force_legacy_world", true)
	root.add_child(game)
	game.autonomy_director.set_enabled(false)
	game.load_standalone_scene(1)
	var loader: ValleySceneLoader = game.scene_loader
	var wb: SummerhouseWorkbench = game.workbench
	var original := loader.room_spec.duplicate(true)
	var hearth := loader.find_record_by_uid("hearth_grand_03")
	var furniture: Node = hearth.node
	for key in Finishes.PAPER.merged(Finishes.JOINERY):
		check(game.catalog.ramp_base_colors.has(key), "catalog ramp " + key)
	wb.set_workbench_open(true)
	wb.set_terra_mode(true)
	await process_frame
	var pick: OptionButton = wb.drawer_items_box.find_child("paper", true, false)
	check(is_instance_valid(pick) and pick.item_count == 7, "six papers and reset in drawer")
	if pick != null:
		pick.item_selected.emit(2)
	await process_frame
	check(loader.room_spec.get("finishes") == {"paper": "wall_butter"}, "dropdown edits only paper")
	check(wb.perform_undo().ok and loader.room_spec == original, "undo restores absent key")
	check(wb.perform_redo().ok and loader.room_spec.finishes.paper == "wall_butter", "redo")
	await process_frame
	pick = wb.drawer_items_box.find_child("paper", true, false)
	check(pick != null and pick.selected == 2, "drawer follows history")
	var counts := wb.get_history_counts()
	wb.apply_room_finishes({"paper": "wall_butter"})
	check(not wb.apply_room_finishes({"paper": "wall_blush", "laying": "bogus"}).ok, "atomic rejection")
	check(loader.room_spec.finishes.paper == "wall_butter" and wb.get_history_counts() == counts, "no redundant history")
	wb.apply_room_finishes({"floor": "terracotta_bakery"})
	check(game.catalog.indoor_floor_mat.get_shader_parameter("floor_pattern") == 0, "color independent of layout")
	for layout in Finishes.LAYING:
		wb.apply_room_finishes({"laying": layout})
		check(game.catalog.indoor_floor_mat.get_shader_parameter("floor_pattern") == Finishes.LAYING.keys().find(layout), layout)
		await process_frame
	wb.apply_room_finishes({"motif": "sprig", "trim": "wood_oak", "dado": "fabric_teal"})
	var full_mesh := loader.room_shell_node.get_node("ParametricWallsAndTrim") as MeshInstance3D
	var full_uv: PackedVector2Array = full_mesh.mesh.surface_get_arrays(0)[Mesh.ARRAY_TEX_UV2]
	wb.paint_indoor_wall_zone("back_center", "oak_warm")
	var mesh := loader.room_shell_node.get_node("ParametricWallsAndTrim") as MeshInstance3D
	var uv2: PackedVector2Array = mesh.mesh.surface_get_arrays(0)[Mesh.ARRAY_TEX_UV2]
	var back := Vector2(3, 8)
	var side := Vector2(3, 9)
	check(uv2.has(back) and uv2.has(side), "back and side pattern coordinates")
	check(uv2.count(back) * 3 == full_uv.count(back) * 2 and uv2.count(side) == full_uv.count(side), "local wall replaces one bay")
	wb.paint_indoor_wall_zone("back_center", "")
	mesh = loader.room_shell_node.get_node("ParametricWallsAndTrim")
	check(mesh.mesh.surface_get_arrays(0)[Mesh.ARRAY_TEX_UV2] == full_uv, "erasing restores pattern")
	wb.perform_undo()
	check(loader.room_spec.floor_zones == original.floor_zones and loader.room_spec.front_wing == original.front_wing, "kitchen floor and shape intact")
	check(loader.find_record_by_uid("hearth_grand_03").node == furniture and loader.room_spec.exit_portal_to == original.exit_portal_to, "furniture and exits intact")
	wb.apply_room_finishes({"seed": 77})
	var saved := loader.room_spec.duplicate(true)
	check(loader.serialize_scene_dict().room_spec == saved, "serialize room")
	wb.set_workbench_open(false)
	game.load_standalone_scene(0)
	check(not wb.apply_room_finishes({"seed": 1}).ok, "outdoors rejected")
	game.load_standalone_scene(1)
	check(loader.room_spec == saved, "room retention")
	wb.apply_room_finishes({})
	check(not loader.room_spec.has("finishes") and loader.room_spec.wall_zones == saved.wall_zones, "reset keeps zones")
	wb.clear_indoor_zones()
	check(not loader.room_spec.has("wall_zones"), "clear zones")
	print("ROOM_FINISHES_CHECK %d checks, %d failures" % [checks, failures])
	quit(1 if failures else 0)
