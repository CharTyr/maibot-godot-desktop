extends Control

const Yard = preload("res://scripts/isle/world/isle_personal_yard.gd")
const Actions = preload("res://scripts/isle/agents/isle_yard_actions.gd")
const ButtonKey = preload("res://scripts/isle/ui/isle_millennium_button.gd")
var k: Node
var toggle: ButtonKey
var lines: MeshInstance3D
var revision := []


func setup(kernel: Node) -> void:
	k = kernel
	mouse_filter = MOUSE_FILTER_IGNORE
	set_anchors_preset(PRESET_FULL_RECT)
	toggle = ButtonKey.new("", "随屋迁移", "mint", Vector2(142, 26), false, "✓ 连同庭院移走")
	toggle.position = Vector2(10, 10)
	toggle.hide()
	add_child(toggle)
	toggle.pressed.connect(func():
		if k.is_building_place_mode():
			k._building_place_mode.move_yard = not k._building_place_mode.get("move_yard", true)
	)
	lines = MeshInstance3D.new()
	lines.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	k._outdoor_root.add_child(lines)


func _process(_delta: float) -> void:
	if k == null or not is_instance_valid(lines):
		return
	toggle.visible = k._building_place_mode.get("is_relocate", false)
	if toggle.visible:
		var label := "✓ 连同庭院移走" if k._building_place_mode.get("move_yard", true) else "□ 连同庭院移走"
		if toggle.display_label != label:
			toggle.display_label = label
			toggle.queue_redraw()
	lines.visible = Actions.busy(k) and not k.interior_stage.is_active and not k.is_away_from_main_island()
	if not lines.visible:
		return
	var tm: Yard.Map = k.tile_map
	var rev := [tm.reset_epoch, tm.nav_revision, tm.terrain_revision]
	if revision == rev:
		return
	revision = rev
	var mesh := ImmediateMesh.new()
	var yards := Yard.derive(tm, k.get("homes"))
	for who in yards:
		var cells: Dictionary = yards[who].cells
		if cells.is_empty():
			continue
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.albedo_color = Yard.COLORS.get(who, Yard.COLORS.get("hero", Color("#8FD6A0")))
		mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLES, mat)
		for c in cells:
			var center := tm.cell_center_world(c.x, c.y) + Vector3.UP * 0.075
			for dir in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
				if cells.has(c + dir):
					continue
				var n := Vector3(dir.x, 0, dir.y)
				var side := Vector3(-dir.y, 0, dir.x)
				for j in 3:
					var a := center + n * 0.86 + side * (-0.86 + j * 0.66)
					var b := a + n * 0.12
					var d := side * 0.4
					for v in [a, b, a + d, b, b + d, a + d]:
						mesh.surface_add_vertex(v)
		mesh.surface_end()
	lines.mesh = mesh
