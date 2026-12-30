extends SceneTree
## Regression check for procedural critter pixel cohesion.
## Verifies that each critter gets local toon materials with one shared pixel
## origin and stable lighting, while the catalog's shared world material stays unchanged.

const Sculpt = preload("res://scripts/isle/world/isle_critter_3d_sculpt.gd")
const Bug = preload("res://scripts/isle/world/isle_critter_bug_3d.gd")
const Sea = preload("res://scripts/isle/world/isle_critter_sea_3d.gd")
const Book = preload("res://scripts/voxel_character/voxel_paint_book.gd")
const Rig = preload("res://scripts/voxel_character/voxel_actor_rig.gd")

var passed := 0
var failed := 0


func _check(ok: bool, label: String) -> void:
	if ok:
		passed += 1
	else:
		failed += 1
		push_error("[FAIL] " + label)


func _shader_declares_uniform(shader: Shader, uniform_name: String) -> bool:
	if shader == null:
		return false
	var params: Array = RenderingServer.get_shader_parameter_list(shader.get_rid())
	for param_v in params:
		var param := param_v as Dictionary
		if String(param.get("name", "")) == uniform_name:
			return true
	return false


func _check_rig(root: Node3D, label: String) -> void:
	var mats_v: Variant = root.get_meta("_critter_pixel_materials", null)
	_check(mats_v is Array and not (mats_v as Array).is_empty(), label + " has local materials")
	if not (mats_v is Array):
		return
	for mat_v in mats_v as Array:
		var mat := mat_v as ShaderMaterial
		_check(mat != null, label + " material is ShaderMaterial")
		if mat == null:
			continue
		var shader := mat.shader
		_check(shader != null, label + " has a bound shader")
		if shader != null:
			var shader_path := String(shader.resource_path)
			_check(shader_path.ends_with("toon_palette_opaque.gdshader"), label + " binds the active opaque toon shader")
			_check(_shader_declares_uniform(shader, "snap_to_pixel_grid"), label + " shader declares pixel snap uniform")
			_check(_shader_declares_uniform(shader, "rig_world_origin"), label + " shader declares rig origin uniform")
			_check(_shader_declares_uniform(shader, "pixel_dither_strength"), label + " shader declares dither uniform")
		_check(mat.get_shader_parameter("snap_to_pixel_grid") == true, label + " enables pixel snap")
		_check(is_zero_approx(float(mat.get_shader_parameter("pixel_dither_strength"))), label + " disables lighting dither")
		var expected_origin := root.global_position if root.is_inside_tree() else root.position
		_check((mat.get_shader_parameter("rig_world_origin") as Vector3).is_equal_approx(expected_origin), label + " shares rig origin")


func _read_source(path: String) -> String:
	var file := FileAccess.open(path, FileAccess.READ)
	return file.get_as_text() if file != null else ""


func _check_pixel_clean_contracts() -> void:
	var outline_src := _read_source("res://shaders/outline_post.gdshader")
	_check(outline_src.contains("bool is_thin_1px") and outline_src.contains("vec3 thin_ink_col") and outline_src.contains("is_thin_1px"), "outline keeps thin one-pixel palette preservation")
	_check(outline_src.contains("bool crease_has_support") and outline_src.contains("crease_has_support && (dn > normal_threshold)") and outline_src.contains("crease_has_support && z_c < 160.0"), "outline gates crease and cavity AO on neighborhood support")

	var nature_inc_src := _read_source("res://shaders/nature.gdshaderinc")
	_check(nature_inc_src.contains("vec3 mv_compat_point_radiance(vec3 base_lin, vec3 add_lin)"), "nature.gdshaderinc defines WebGL2 additive point-light sRGB parity helper")
	for sh_rel in [
		"res://shaders/meadow_grass.gdshader",
		"res://shaders/toon_palette_opaque.gdshader",
		"res://shaders/toon_palette.gdshader",
		"res://shaders/indoor_floor.gdshader",
		"res://shaders/acnh_water.gdshader",
		"res://shaders/voxel_character.gdshader",
		"res://shaders/resident_sprite3d.gdshader",
	]:
		var sh_src := _read_source(sh_rel)
		_check(sh_src.contains("mv_compat_point_radiance("), sh_rel + " guards RENDERER_COMPATIBILITY point-light pass against additive sRGB blowout")

	var rig_src := _read_source("res://scripts/voxel_character/voxel_actor_rig.gd")
	var head_top_u := 8.0
	var scalp_u := head_top_u + Rig.HAIR_SHELL_OFFSET_U
	_check(rig_src.contains("const HAIR_SHELL_OFFSET_U") and Rig.HAIR_SHELL_OFFSET_U >= 0.10, "hair shell keeps a stable depth offset")
	_check(head_top_u < scalp_u and scalp_u < Rig.CROWN_CAP_BOTTOM_Y_U, "head, scalp shell, and CrownCap remain strictly separated")
	_check(rig_src.contains("var top_vox := body_h + CROWN_CAP_CENTER_Y_U + CROWN_CAP_HEIGHT_U * 0.5"), "head-top framing follows CrownCap top depth")
	_check(is_equal_approx(Rig.pixel_heading_deg(0.0), 0.0) and is_equal_approx(Rig.pixel_heading_deg(22.5), 0.0) and is_equal_approx(Rig.pixel_heading_deg(45.0), 36.0) and is_equal_approx(Rig.pixel_heading_deg(90.0), 68.0) and is_equal_approx(Rig.pixel_heading_deg(135.0), 135.0) and is_equal_approx(Rig.pixel_heading_deg(-180.0), -180.0), "voxel rig exposes stable eight-way render headings")
	var actor_src := _read_source("res://scripts/valley_resident_actor.gd")
	_check(actor_src.contains("rel_yaw_deg = VoxelRigScript.pixel_heading_deg(rel_yaw_raw)") and actor_src.contains("desk_yaw_deg = VoxelRigScript.pixel_heading_deg"), "resident walking and desktop mirror use eight-way render headings")

	var bug_src := _read_source("res://scripts/isle/world/isle_critter_bug_3d.gd")
	_check(bug_src.contains("0.046 if is_monarch") and bug_src.contains("0.040 if is_monarch"), "Monarch wing plates retain a native-pixel thickness")
	_check(bug_src.contains("0.050 if is_banded"), "Banded Dragonfly wing plates retain a native-pixel thickness")
	_check(bug_src.contains("0.030 if is_orchid") and bug_src.contains("0.018 if is_orchid"), "Orchid Mantis legs retain a readable radius")
	var sea_src := _read_source("res://scripts/isle/world/isle_critter_sea_3d.gd")
	_check(sea_src.contains("Vector3(0.39, 0.075, 0.39)") and sea_src.contains("[0.050, 0.040, 0.030, 0.018]") and sea_src.contains("[0.018, 0.010]"), "Moon Jellyfish bell rim and trails retain stable thickness")

	var book := Book.new()
	book.settings["hat"] = 0
	book.settings["rear"] = 0
	book.rebuild()
	var rig := Rig.new()
	rig.setup(book)
	var crown_parent := rig.curtains.get("头顶") as Node3D
	var scalp := crown_parent.get_node_or_null("头顶发底") as MeshInstance3D if crown_parent != null else null
	var crown := crown_parent.get_node_or_null("CrownCap") as MeshInstance3D if crown_parent != null else null
	var scalp_y := scalp.position.y + scalp.mesh.get_aabb().end.y if scalp != null and scalp.mesh != null else -INF
	var crown_bottom := crown.position.y + crown.mesh.get_aabb().position.y if crown != null and crown.mesh != null else INF
	_check(scalp != null and crown != null and scalp_y < crown_bottom, "runtime hair shell stays below CrownCap without overlap")
	if rig != null and is_instance_valid(rig):
		rig.free()


func _initialize() -> void:
	var catalog := ValleyCatalog.new()
	catalog.load_all()
	_check_pixel_clean_contracts()

	var shared := catalog.get_surface_material("palette", "warm", {})
	_check(String(shared.shader.resource_path).ends_with("toon_palette_opaque.gdshader"), "shared outdoor material uses opaque toon shader")
	_check(_shader_declares_uniform(shared.shader, "snap_to_pixel_grid"), "opaque toon shader declares pixel snap uniform")
	_check(_shader_declares_uniform(shared.shader, "rig_world_origin"), "opaque toon shader declares rig origin uniform")
	_check(_shader_declares_uniform(shared.shader, "pixel_dither_strength"), "opaque toon shader declares dither uniform")
	_check(shared.get_shader_parameter("snap_to_pixel_grid") != true, "shared catalog material keeps pixel snap disabled")
	_check(shared.get_shader_parameter("pixel_dither_strength") == 1.0, "shared catalog material keeps dither default")

	var holder := Node3D.new()
	root.add_child(holder)
	var bug := Bug.build_bug_node("bug_common_butterfly", {}, catalog, false, false)
	holder.add_child(bug)
	bug.position = Vector3(1.25, 0.42, -0.75)
	Bug.animate_bug_3d(bug, 0.25, 0.0, 0.0, true, true, "idle")
	shared.set_shader_parameter("time_of_day_shade_bias", 0.37)
	Bug.animate_bug_3d(bug, 0.26, 0.0, 0.0, true, true, "idle")
	var bug_mats := bug.get_meta("_critter_pixel_materials", []) as Array
	if not bug_mats.is_empty():
		_check(is_equal_approx(float((bug_mats[0] as ShaderMaterial).get_shader_parameter("time_of_day_shade_bias")), 0.37), "bug local materials follow catalog lighting")
	_check_rig(bug, "bug after animation")

	var sea := Sea.build_sea_node("sea_octopus", {}, catalog, false, false)
	holder.add_child(sea)
	sea.position = Vector3(-1.1, 0.3, 0.8)
	Sea.animate_sea_3d(sea, 0.25, 0.0)
	_check_rig(sea, "sea after animation")

	print("ISLE_CRITTER_PIXEL_CLEAN_CHECK pass=%d fail=%d" % [passed, failed])
	holder.free()
	quit(1 if failed else 0)
