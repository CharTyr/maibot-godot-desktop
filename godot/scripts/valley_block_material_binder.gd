extends RefCounted
class_name ValleyBlockMaterialBinder
## Lightweight block material binding, rain-canopy list, logical transform,
## and biome sky backdrop palette extracted from Legacy ValleySceneLoader for Live Isle.

const SOLID_RAIN_CANOPY_BLOCKS: Array[String] = [
	"porch_awning_2m",
	"awning_striped_cafe_3m",
	"ugc_market_stall",
	"outdoor_cafe_bistro_set",
	"bldg_stone_well_canopy",
	"greenhouse_roof_3m",
	"roof_gable_terracotta_4m",
	"roof_shed_slate_3m",
]

const BIOME_BG_COLORS: Dictionary = {
	"meadow_summer": "#588243",
	"autumn_ochre": "#A67E3E",
	"misty_coast": "#528379",
	"arid_sandstone": "#B8925E",
}


static func get_biome_bg_color(biome_id: String) -> Color:
	return Color(String(BIOME_BG_COLORS.get(biome_id, "#588243")))


static func bind_block_materials_with_catalog(
	catalog_ref: ValleyCatalog,
	node: Node,
	glass_mode: String,
	remap_dict: Dictionary,
	is_ghost: bool,
	lamp_off: bool = false
) -> void:
	if catalog_ref == null or node == null:
		return
	if node is MeshInstance3D:
		var mi: MeshInstance3D = node as MeshInstance3D
		if mi.mesh != null:
			for s_idx in range(mi.mesh.get_surface_count()):
				var orig_mat: Material = mi.mesh.surface_get_material(s_idx)
				var m_name: String = orig_mat.resource_name if orig_mat != null else ""
				if orig_mat is BaseMaterial3D and (orig_mat as BaseMaterial3D).albedo_texture != null:
					(orig_mat as BaseMaterial3D).albedo_texture = null
				var slot_kind: String = "palette"
				if "glass" in m_name:
					slot_kind = "glass"
				elif "foliage" in m_name:
					slot_kind = "foliage"
				elif "shadow_gobo" in m_name:
					slot_kind = "shadow_gobo"
				var override_mat: ShaderMaterial
				if lamp_off and slot_kind == "glass":
					# Use a pooled, non-emissive shade that follows ambient light.
					override_mat = catalog_ref.get_surface_material("palette", "warm", {"window_night": "stone_warm", "window_day": "stone_warm"})
				else:
					override_mat = catalog_ref.get_surface_material(slot_kind, glass_mode, remap_dict, is_ghost)
				mi.set_surface_override_material(s_idx, override_mat)
	for child in node.get_children():
		bind_block_materials_with_catalog(catalog_ref, child, glass_mode, remap_dict, is_ghost, lamp_off)


static func logical_transform(rec: Dictionary) -> Transform3D:
	var d: Dictionary = rec.get("data", {}) as Dictionary
	var p: Array = d.get("pos", [0.0, 0.0, 0.0]) as Array
	var scale_x: float = -1.0 if bool(d.get("mirror_x", false)) else 1.0
	var basis: Basis = Basis(Vector3.UP, deg_to_rad(float(d.get("rot_y", 0.0)))) * Basis.from_scale(Vector3(scale_x, 1.0, 1.0))
	if p.size() >= 3:
		return Transform3D(basis, Vector3(float(p[0]), float(p[1]), float(p[2])))
	return Transform3D(basis, Vector3.ZERO)
