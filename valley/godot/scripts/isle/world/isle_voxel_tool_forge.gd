extends RefCounted
class_name IsleVoxelToolForge
## True 3D Voxel Tool & Handheld Prop Forge for MaiValley.
##
## Built at exact 1:1 game-pixel voxel granularity:
##   V = 0.0625 m (= 0.5 * VoxelPatchMesh.UNIT_M = 1.000 game px/voxel at 16 px/m),
## matching VoxelActorRig's face/body/clothing/hair texels pixel-for-pixel!
##
## Every tool & festival handheld:
##   - Renders via `voxel_character.gdshader` (solid=true): stepped cel bands, warm shadows,
##     day/night ambient floor, mountain shadows, pixel-grid snapping synced to the character rig,
##     and guaranteed ZERO pure-black pixels (M1 contract).
##   - Has origin (0, 0, 0) at its EXACT palm grip center so it locks cleanly inside the
##     3D voxel character's animated hand bone across all 8 facings, walk cycles, sitting & fishing!
##   - Has a distinct handcrafted 3D voxel silhouette per tier (flimsy / stone / standard / iron / golden),
##     supports paint_ramp customization, and is shared identically across live world, shop shelves,
##     dropped pickups, and 3D-baked 32x32 UI thumbnails (WYSIWYG).

const PaintShader = preload("res://shaders/voxel_character.gdshader")
const V: float = 0.0625 # 1/16 m = exact 1.0 game pixel per voxel!

const VOXEL_TOOL_IDS: PackedStringArray = [
	"fishing_rod_flimsy", "fishing_rod", "fishing_rod_golden",
	"bug_net_flimsy", "bug_net", "bug_net_golden",
	"camp_axe_flimsy", "camp_axe_stone", "camp_axe_iron", "camp_axe_golden",
	"shovel_flimsy", "shovel", "shovel_golden",
	"watering_can_flimsy", "watering_can", "watering_can_golden",
	"vault_pole", "ladder", "star_wand",
	"spring_lantern_hand", "glow_lightstick", "pinwheel", "uchiwa_fan", "gift_sack",
	"umbrella", "rain_umbrella",
]

static var _palette_ramps_cache: Dictionary = {}
static var _tool_cache: Dictionary = {}
static var _static_voxel_mat: ShaderMaterial = null
const MAX_TOOL_CACHE: int = 128

const _HAND_POSE_SPECS: Dictionary = {
	"rod": {"mode": "rod", "rot_deg": Vector3(-6.0, 38.0, 14.0), "grip_nudge_v": Vector3(0.0, 0.0, 0.2)},
	"watering_can": {"mode": "hang", "rot_deg": Vector3(4.0, 48.0, 0.0), "grip_nudge_v": Vector3(0.4, -0.3, 0.4)},
	"gift_sack": {"mode": "hang", "rot_deg": Vector3(0.0, 20.0, 0.0), "grip_nudge_v": Vector3(0.5, -0.3, 0.3)},
	"spring_lantern_hand": {"mode": "hang", "rot_deg": Vector3(6.0, 52.0, 0.0), "grip_nudge_v": Vector3(0.3, 0.2, 0.4)},
	"bug_net": {"mode": "carry", "rot_deg": Vector3(14.0, 34.0, 26.0), "grip_nudge_v": Vector3(0.2, 0.0, 0.2)},
	"camp_axe": {"mode": "carry", "rot_deg": Vector3(14.0, 58.0, 24.0), "grip_nudge_v": Vector3(0.2, 0.0, 0.2)},
	"shovel": {"mode": "carry", "rot_deg": Vector3(14.0, 26.0, 24.0), "grip_nudge_v": Vector3(0.2, 0.0, 0.2)},
	"vault_pole": {"mode": "carry", "rot_deg": Vector3(12.0, 18.0, 20.0), "grip_nudge_v": Vector3(0.3, 0.0, 0.2)},
	"ladder": {"mode": "carry", "rot_deg": Vector3(8.0, 22.0, 14.0), "grip_nudge_v": Vector3(1.0, 0.0, 0.2)},
	"umbrella": {"mode": "umbrella", "rot_deg": Vector3(-13.5, 0.0, -4.4), "grip_nudge_v": Vector3(0.30, 0.20, 0.35)},
	"wand_small": {"mode": "carry", "rot_deg": Vector3(12.0, 12.0, 24.0), "grip_nudge_v": Vector3(0.2, 0.0, 0.2)},
	"default": {"mode": "carry", "rot_deg": Vector3(14.0, 24.0, 22.0), "grip_nudge_v": Vector3.ZERO},
}


static func clear_cache() -> void:
	_tool_cache.clear()
	_static_voxel_mat = null


class VoxelMeshBuilder extends RefCounted:
	var st := SurfaceTool.new()
	var has_verts: bool = false

	func _init() -> void:
		st.begin(Mesh.PRIMITIVE_TRIANGLES)

	static func _safe(c: Color) -> Color:
		return Color(maxf(c.r, 0.14), maxf(c.g, 0.10), maxf(c.b, 0.11), 1.0)

	func emit_tri(v0: Vector3, v1: Vector3, v2: Vector3, outward_hint: Vector3, col: Color, uv: Vector2 = Vector2.ZERO) -> void:
		var fn := (v2 - v0).cross(v1 - v0)
		var len_fn := fn.length()
		if len_fn <= 1e-6:
			return
		fn /= len_fn
		has_verts = true
		var sc := _safe(col)
		if fn.dot(outward_hint) >= 0.0:
			for v in [v0, v1, v2]:
				st.set_normal(fn)
				st.set_color(sc)
				st.set_uv(uv)
				st.add_vertex(v)
		else:
			var fn_flip := -fn
			for v in [v0, v2, v1]:
				st.set_normal(fn_flip)
				st.set_color(sc)
				st.set_uv(uv)
				st.add_vertex(v)

	func emit_faceted_quad(p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3, outward_hint: Vector3, col: Color, uv: Vector2 = Vector2.ZERO) -> void:
		emit_tri(p0, p1, p2, outward_hint, col, uv)
		emit_tri(p0, p2, p3, outward_hint, col, uv)

	func _emit_quad(p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3, n: Vector3, col: Color) -> void:
		has_verts = true
		var sc := _safe(col)
		var tri_n := (p1 - p0).cross(p2 - p0)
		if tri_n.dot(n) > 0.0:
			for v in [p0, p2, p1, p0, p3, p2]:
				st.set_normal(n)
				st.set_color(sc)
				st.set_uv(Vector2.ZERO)
				st.add_vertex(v)
		else:
			for v in [p0, p1, p2, p0, p2, p3]:
				st.set_normal(n)
				st.set_color(sc)
				st.set_uv(Vector2.ZERO)
				st.add_vertex(v)

	func rbox(center_v: Vector3, size_v: Vector3, rot_deg: Vector3, col: Color) -> void:
		## Crisp voxel cuboid (in V units) with optional local rotation & VoxelPatchMesh-consistent face shading.
		var basis := Basis.from_euler(Vector3(deg_to_rad(rot_deg.x), deg_to_rad(rot_deg.y), deg_to_rad(rot_deg.z)))
		var c := center_v * V
		var hx := basis.x * (size_v.x * 0.5 * V)
		var hy := basis.y * (size_v.y * 0.5 * V)
		var hz := basis.z * (size_v.z * 0.5 * V)
		var base := _safe(col)
		var c_top := _safe(base.lightened(0.08))
		var c_bot := _safe(base.darkened(0.18))
		var c_front := base
		var c_side := _safe(base.darkened(0.08))
		var c_back := _safe(base.darkened(0.12))

		_emit_quad(c - hx + hy + hz, c + hx + hy + hz, c + hx - hy + hz, c - hx - hy + hz, basis.z, c_front)
		_emit_quad(c + hx + hy - hz, c - hx + hy - hz, c - hx - hy - hz, c + hx - hy - hz, -basis.z, c_back)
		_emit_quad(c + hx + hy + hz, c + hx + hy - hz, c + hx - hy - hz, c + hx - hy + hz, basis.x, c_side)
		_emit_quad(c - hx + hy - hz, c - hx + hy + hz, c - hx - hy + hz, c - hx - hy - hz, -basis.x, c_side)
		_emit_quad(c - hx + hy - hz, c + hx + hy - hz, c + hx + hy + hz, c - hx + hy + hz, basis.y, c_top)
		_emit_quad(c - hx - hy + hz, c + hx - hy + hz, c + hx - hy - hz, c - hx - hy - hz, -basis.y, c_bot)

	func box(center_v: Vector3, size_v: Vector3, col: Color) -> void:
		rbox(center_v, size_v, Vector3.ZERO, col)

	func beam(p0_v: Vector3, p1_v: Vector3, thick_v: Vector2, col: Color) -> void:
		## Oriented voxel beam spanning p0_v -> p1_v with cross-section thick_v (X, Z in V units).
		var diff := p1_v - p0_v
		var length := diff.length()
		if length < 0.001:
			return
		var mid := (p0_v + p1_v) * 0.5
		var y_ax := diff / length
		var ref_up := Vector3.FORWARD if absf(y_ax.dot(Vector3.UP)) > 0.94 else Vector3.UP
		var x_ax := ref_up.cross(y_ax).normalized()
		var z_ax := x_ax.cross(y_ax).normalized()
		var basis := Basis(x_ax, y_ax, z_ax)
		var c := mid * V
		var hx := basis.x * (thick_v.x * 0.5 * V)
		var hy := basis.y * (length * 0.5 * V)
		var hz := basis.z * (thick_v.y * 0.5 * V)
		var base := _safe(col)
		var c_top := _safe(base.lightened(0.08))
		var c_bot := _safe(base.darkened(0.18))
		var c_side := _safe(base.darkened(0.08))
		var c_back := _safe(base.darkened(0.12))
		_emit_quad(c - hx + hy + hz, c + hx + hy + hz, c + hx - hy + hz, c - hx - hy + hz, basis.z, base)
		_emit_quad(c + hx + hy - hz, c - hx + hy - hz, c - hx - hy - hz, c + hx - hy - hz, -basis.z, c_back)
		_emit_quad(c + hx + hy + hz, c + hx + hy - hz, c + hx - hy - hz, c + hx - hy + hz, basis.x, c_side)
		_emit_quad(c - hx + hy - hz, c - hx + hy + hz, c - hx - hy + hz, c - hx - hy - hz, -basis.x, c_side)
		_emit_quad(c - hx + hy - hz, c + hx + hy - hz, c + hx + hy + hz, c - hx + hy + hz, basis.y, c_top)
		_emit_quad(c - hx - hy + hz, c + hx - hy + hz, c + hx - hy - hz, c - hx - hy - hz, -basis.y, c_bot)

	func voxel_oct_cyl(center_v: Vector3, radius_v: float, height_v: float, col: Color) -> void:
		## True non-overlapping 8-sided octagonal prism (zero coplanar Z-fighting on top/bottom caps).
		var c := center_v * V
		var hy := height_v * 0.5 * V
		var r_m := (radius_v / cos(PI / 8.0)) * V * 0.94
		var base := _safe(col)
		var c_top := _safe(base.lightened(0.08))
		var c_bot := _safe(base.darkened(0.18))
		var ring_t: Array[Vector3] = []
		var ring_b: Array[Vector3] = []
		for i in range(8):
			var ang := (float(i) + 0.5) * TAU / 8.0
			var dx := cos(ang) * r_m
			var dz := sin(ang) * r_m
			ring_t.append(Vector3(c.x + dx, c.y + hy, c.z + dz))
			ring_b.append(Vector3(c.x + dx, c.y - hy, c.z + dz))
		for i in range(8):
			var ni := (i + 1) % 8
			var mid_ang := (float(i) + 1.0) * TAU / 8.0
			var side_n := Vector3(cos(mid_ang), 0.0, sin(mid_ang))
			var side_c := base if side_n.z >= 0.25 else (_safe(base.darkened(0.12)) if side_n.z <= -0.25 else _safe(base.darkened(0.07)))
			_emit_quad(ring_t[i], ring_t[ni], ring_b[ni], ring_b[i], side_n, side_c)
		for i in range(1, 7):
			emit_tri(ring_t[0], ring_t[i + 1], ring_t[i], Vector3.UP, c_top)
			emit_tri(ring_b[0], ring_b[i], ring_b[i + 1], Vector3.DOWN, c_bot)

	func commit_mesh() -> ArrayMesh:
		if not has_verts:
			return null
		st.index()
		return st.commit()

	func commit_to(parent: Node3D, mat: Material, title: String) -> MeshInstance3D:
		if not has_verts:
			return null
		var mi := MeshInstance3D.new()
		mi.name = title
		mi.mesh = commit_mesh()
		mi.material_override = mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		parent.add_child(mi)
		return mi


static func has_voxel_tool(prop_id: String) -> bool:
	return VOXEL_TOOL_IDS.has(prop_id.strip_edges().to_lower())


static func _make_voxel_mat() -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = PaintShader
	mat.set_shader_parameter("solid", true)
	mat.set_shader_parameter("snap_to_pixel_grid", false)
	mat.set_shader_parameter("night_ambient_floor", Color(0.95, 0.95, 0.98, 1.0))
	return mat


static func _get_static_voxel_mat() -> ShaderMaterial:
	if _static_voxel_mat == null:
		_static_voxel_mat = _make_voxel_mat()
	return _static_voxel_mat


static func sync_tool_shader(
	tool_root: Node3D,
	rig_world_origin: Vector3,
	night_ambient_floor: Color,
	snap_to_pixel_grid: bool,
	swim_waterline_uv: float = 1.0,
	swim_waterline_world_y: float = -999.0,
	swim_submerge_mix: float = 0.0
) -> void:
	if tool_root == null or not is_instance_valid(tool_root):
		return
	var mat := tool_root.get_meta("voxel_tool_mat", null) as ShaderMaterial
	if mat == null or mat == _static_voxel_mat:
		return
	if not tool_root.has_meta("_sh_orig") or (tool_root.get_meta("_sh_orig") as Vector3).distance_squared_to(rig_world_origin) > 1e-8:
		mat.set_shader_parameter("rig_world_origin", rig_world_origin)
		tool_root.set_meta("_sh_orig", rig_world_origin)
	if not tool_root.has_meta("_sh_nf") or not (tool_root.get_meta("_sh_nf") as Color).is_equal_approx(night_ambient_floor):
		mat.set_shader_parameter("night_ambient_floor", night_ambient_floor)
		tool_root.set_meta("_sh_nf", night_ambient_floor)
	if not tool_root.has_meta("_sh_snap") or bool(tool_root.get_meta("_sh_snap")) != snap_to_pixel_grid:
		mat.set_shader_parameter("snap_to_pixel_grid", snap_to_pixel_grid)
		tool_root.set_meta("_sh_snap", snap_to_pixel_grid)
	if not tool_root.has_meta("_sh_sw_uv") or absf(float(tool_root.get_meta("_sh_sw_uv")) - swim_waterline_uv) > 1e-4:
		mat.set_shader_parameter("swim_waterline_uv", swim_waterline_uv)
		tool_root.set_meta("_sh_sw_uv", swim_waterline_uv)
	if not tool_root.has_meta("_sh_sw_y") or absf(float(tool_root.get_meta("_sh_sw_y")) - swim_waterline_world_y) > 1e-4:
		mat.set_shader_parameter("swim_waterline_world_y", swim_waterline_world_y)
		tool_root.set_meta("_sh_sw_y", swim_waterline_world_y)
	if not tool_root.has_meta("_sh_sw_mix") or absf(float(tool_root.get_meta("_sh_sw_mix")) - swim_submerge_mix) > 1e-4:
		mat.set_shader_parameter("swim_submerge_mix", swim_submerge_mix)
		tool_root.set_meta("_sh_sw_mix", swim_submerge_mix)


static func _paint_ramp_triad(paint_ramp: String, def_hi: Color, def_mid: Color, def_dk: Color) -> Array[Color]:
	match paint_ramp.strip_edges().to_lower():
		"wood_oak", "natural":
			return [Color("#DEA868"), Color("#BE8444"), Color("#84542A")]
		"wood_dark", "walnut":
			return [Color("#966B50"), Color("#6C4632"), Color("#482C22")]
		"fabric_cream", "cream":
			return [Color("#FFFBF0"), Color("#EBDDC4"), Color("#BCA688")]
		"fabric_teal", "mint":
			return [Color("#86DCBA"), Color("#48A88A"), Color("#2E7062")]
		"fabric_coral", "coral":
			return [Color("#F69C88"), Color("#DE624E"), Color("#A23A34")]
		"fabric_navy", "navy":
			return [Color("#7B98D4"), Color("#425D96"), Color("#2B3D68")]
	return [def_hi, def_mid, def_dk]


static func get_hand_pose_spec(prop_id: String) -> Dictionary:
	var pid := prop_id.strip_edges().to_lower()
	if pid.begins_with("fishing_rod"):
		return _HAND_POSE_SPECS["rod"] as Dictionary
	if pid.begins_with("watering_can"):
		return _HAND_POSE_SPECS["watering_can"] as Dictionary
	if pid == "gift_sack":
		return _HAND_POSE_SPECS["gift_sack"] as Dictionary
	if pid == "spring_lantern_hand":
		return _HAND_POSE_SPECS["spring_lantern_hand"] as Dictionary
	if pid.begins_with("bug_net"):
		return _HAND_POSE_SPECS["bug_net"] as Dictionary
	if pid.begins_with("camp_axe"):
		return _HAND_POSE_SPECS["camp_axe"] as Dictionary
	if pid.begins_with("shovel"):
		return _HAND_POSE_SPECS["shovel"] as Dictionary
	if pid == "vault_pole":
		return _HAND_POSE_SPECS["vault_pole"] as Dictionary
	if pid == "ladder":
		return _HAND_POSE_SPECS["ladder"] as Dictionary
	if pid in ["umbrella", "rain_umbrella"]:
		return _HAND_POSE_SPECS["umbrella"] as Dictionary
	if pid in ["star_wand", "glow_lightstick", "pinwheel", "uchiwa_fan"]:
		return _HAND_POSE_SPECS["wand_small"] as Dictionary
	return _HAND_POSE_SPECS["default"] as Dictionary


static func _ensure_palette_ramps() -> void:
	if not _palette_ramps_cache.is_empty():
		return
	var path := "res://assets/palette/palette_lookup.json"
	if FileAccess.file_exists(path):
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
		if parsed is Dictionary:
			var ramps_d: Dictionary = (parsed as Dictionary).get("ramps", {}) as Dictionary
			for r_name in ramps_d.keys():
				var entry: Dictionary = ramps_d[r_name] as Dictionary
				var cols_raw: Array = entry.get("colors", []) as Array
				if cols_raw.size() >= 5:
					var arr_c: Array[Color] = []
					for ci in range(5):
						arr_c.append(Color(String(cols_raw[ci])))
					_palette_ramps_cache[String(r_name)] = {
						"row": int(entry.get("row", 0)),
						"colors": arr_c,
					}
	if not _palette_ramps_cache.has("fabric_coral"):
		_palette_ramps_cache["fabric_coral"] = {
			"row": 22,
			"colors": [Color("#F9B7A2"), Color("#E5816E"), Color("#C45C54"), Color("#943F44"), Color("#692C36")],
		}


static func _get_palette_ramp_5(ramp_name: String) -> Dictionary:
	_ensure_palette_ramps()
	var key := ramp_name.strip_edges().to_lower()
	if _palette_ramps_cache.has(key):
		return _palette_ramps_cache[key] as Dictionary
	return _palette_ramps_cache["fabric_coral"] as Dictionary


static func _tool_cache_key(pid: String, paint_ramp: String, hand_side: int) -> String:
	var uses_paint := (pid in ["fishing_rod", "bug_net", "camp_axe_iron", "shovel", "watering_can", "vault_pole", "umbrella", "rain_umbrella"])
	var p_key := paint_ramp.strip_edges().to_lower() if uses_paint else ""
	var uses_hand := (pid in ["umbrella", "rain_umbrella", "ladder", "fishing_rod", "fishing_rod_golden"])
	var h_key := (1 if hand_side >= 0 else -1) if uses_hand else 0
	return "%s|%s|%d" % [pid, p_key, h_key]


static func _build_cached_tool_data(pid: String, paint_ramp: String, hand_side: int) -> Dictionary:
	var ckey := _tool_cache_key(pid, paint_ramp, hand_side)
	if _tool_cache.has(ckey):
		return _tool_cache[ckey] as Dictionary

	var b := VoxelMeshBuilder.new()
	var data: Dictionary = {
		"main_mesh": null,
		"sub_node_name": "",
		"sub_mesh_name": "",
		"sub_pos": Vector3.ZERO,
		"sub_mesh": null,
		"anchor_name": "",
		"anchor_pos": Vector3.ZERO,
		"emissive_glow": false,
		"light": {},
	}
	match pid:
		"fishing_rod_flimsy", "fishing_rod", "fishing_rod_golden":
			_build_fishing_rod_data(data, b, pid, paint_ramp, hand_side)
		"bug_net_flimsy", "bug_net", "bug_net_golden":
			_build_bug_net(b, pid, paint_ramp)
		"camp_axe_flimsy", "camp_axe_stone", "camp_axe_iron", "camp_axe_golden":
			_build_axe(b, pid, paint_ramp)
		"shovel_flimsy", "shovel", "shovel_golden":
			_build_shovel(b, pid, paint_ramp)
		"watering_can_flimsy", "watering_can", "watering_can_golden":
			_build_watering_can_data(data, b, pid, paint_ramp)
		"vault_pole":
			_build_vault_pole(b, paint_ramp)
		"ladder":
			_build_ladder(b, hand_side)
		"star_wand":
			_build_star_wand_data(data, b)
		"spring_lantern_hand":
			_build_spring_lantern_data(data, b)
		"glow_lightstick":
			_build_glow_lightstick_data(data, b)
		"pinwheel":
			_build_pinwheel_data(data, b)
		"uchiwa_fan":
			_build_uchiwa_fan(b)
		"gift_sack":
			_build_gift_sack(b)
		"umbrella", "rain_umbrella":
			_build_umbrella(b, paint_ramp, hand_side)

	data["main_mesh"] = b.commit_mesh()
	if _tool_cache.size() >= MAX_TOOL_CACHE:
		_tool_cache.erase(_tool_cache.keys()[0])
	_tool_cache[ckey] = data
	return data


static func build_voxel_tool(
	prop_id: String,
	paint_ramp: String = "",
	hand_side: int = 1,
	include_light: bool = true,
	shared_static_mat: bool = false
) -> Node3D:
	var pid := prop_id.strip_edges().to_lower()
	if not has_voxel_tool(pid):
		return null

	var data: Dictionary = _build_cached_tool_data(pid, paint_ramp, hand_side)
	var root := Node3D.new()
	root.name = "VoxelTool_%s" % pid
	var mat: ShaderMaterial = _get_static_voxel_mat() if shared_static_mat else _make_voxel_mat()

	var main_mesh := data.get("main_mesh", null) as ArrayMesh
	if main_mesh != null:
		var mi := MeshInstance3D.new()
		mi.name = "ToolVoxelMesh"
		mi.mesh = main_mesh
		mi.material_override = mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		root.add_child(mi)

	var anchor_name := String(data.get("anchor_name", ""))
	if not anchor_name.is_empty():
		var anc := Node3D.new()
		anc.name = anchor_name
		anc.position = data.get("anchor_pos", Vector3.ZERO) as Vector3
		root.add_child(anc)

	var sub_node_name := String(data.get("sub_node_name", ""))
	var sub_node: Node3D = null
	if not sub_node_name.is_empty():
		sub_node = Node3D.new()
		sub_node.name = sub_node_name
		sub_node.position = data.get("sub_pos", Vector3.ZERO) as Vector3
		root.add_child(sub_node)
		var sub_mesh := data.get("sub_mesh", null) as ArrayMesh
		if sub_mesh != null:
			var smi := MeshInstance3D.new()
			smi.name = String(data.get("sub_mesh_name", "SubVoxelMesh"))
			smi.mesh = sub_mesh
			smi.material_override = mat
			smi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
			sub_node.add_child(smi)

	if bool(data.get("emissive_glow", false)):
		root.set_meta("emissive_glow", true)
	var lspec: Dictionary = data.get("light", {}) as Dictionary
	if not lspec.is_empty() and include_light and RenderingServer.get_current_rendering_method() != "gl_compatibility":
		var ol := OmniLight3D.new()
		ol.name = String(lspec.get("name", "ToolGlow"))
		ol.position = lspec.get("pos", Vector3.ZERO) as Vector3
		ol.light_color = lspec.get("color", Color("#FFE084")) as Color
		ol.light_energy = float(lspec.get("energy", 0.65))
		ol.omni_range = float(lspec.get("range", 3.2))
		ol.shadow_enabled = false
		if bool(lspec.get("on_sub", false)) and sub_node != null:
			sub_node.add_child(ol)
		else:
			root.add_child(ol)

	root.set_meta("prop_id", pid)
	root.set_meta("voxel_tool_3d", true)
	root.set_meta("voxel_tool_mat", mat)
	return root


# ==============================================================================
# 1. FISHING RODS (flimsy rustic branch / standard cobalt sport + reel / golden star rod)
#    Origin (0, 0, 0) = palm grip! Arches HIGH upward & forward (+Y, +Z) so full arch + bobber
#    read clearly in front, side & back views AND RodTipAnchor projects > 1.5m out!
# ==============================================================================
static func _build_fishing_rod_data(data: Dictionary, b: VoxelMeshBuilder, pid: String, paint_ramp: String, hand_side: int = 1) -> void:
	var is_flimsy := pid.ends_with("_flimsy")
	var is_golden := pid.ends_with("_golden")
	var crank_sx: float = 1.0 if hand_side >= 0 else -1.0

	var grip_hi := Color("#C98E54") if is_flimsy else (Color("#D84E48") if is_golden else Color("#BD8248"))
	var grip_dk := Color("#6E442A") if is_flimsy else (Color("#822A2E") if is_golden else Color("#664028"))
	var shaft_triad := _paint_ramp_triad(
		paint_ramp if pid == "fishing_rod" else "",
		Color("#CDA266") if is_flimsy else (Color("#F7D458") if is_golden else Color("#62A2D4")),
		Color("#A67A44") if is_flimsy else (Color("#DFA42B") if is_golden else Color("#3E74A8")),
		Color("#724E2A") if is_flimsy else (Color("#A6701A") if is_golden else Color("#2A5076"))
	)
	var brass_hi := Color("#F9D86A")
	var brass_mid := Color("#D4982A")
	var iron := Color("#464E62")
	var twine := Color("#D8B880")
	var cream := Color("#FAF2DF")
	var coral := Color("#DF4A42")
	var ruby := Color("#CE384E")

	# Butt pommel & palm grip centered at (0, 0, 0) angled gracefully upward (+Y/+Z)
	b.beam(Vector3(0.0, -3.2, -1.6), Vector3(0.0, 3.0, 1.5), Vector2(2.1, 2.1), grip_hi)
	b.box(Vector3(0.0, -3.4, -1.7), Vector3(2.3, 1.4, 1.5), grip_dk)
	b.box(Vector3(0.0, -0.6, -0.3), Vector3(2.25, 1.1, 1.1), grip_dk)
	b.box(Vector3(0.0, 2.5, 1.3), Vector3(2.4, 1.3, 1.3), twine if is_flimsy else brass_mid)

	var tip_v := Vector3(0.0, 22.8, 15.2)
	if is_flimsy:
		# Crooked rustic branch with bark knots & hemp lashings (distinct organic silhouette!)
		b.beam(Vector3(0.0, 2.8, 1.4), Vector3(0.7, 10.6, 5.4), Vector2(1.85, 1.85), shaft_triad[1])
		b.box(Vector3(1.1, 8.2, 4.2), Vector3(1.2, 1.2, 1.2), shaft_triad[2])
		b.beam(Vector3(0.7, 10.6, 5.4), Vector3(-0.5, 17.4, 9.8), Vector2(1.5, 1.5), shaft_triad[0])
		b.box(Vector3(0.2, 14.0, 7.6), Vector3(1.8, 1.1, 1.3), twine)
		b.beam(Vector3(-0.5, 17.4, 9.8), Vector3(0.0, 20.6, 14.2), Vector2(1.25, 1.25), shaft_triad[0])
		b.box(Vector3(0.0, 1.0, 2.8), Vector3(1.5, 1.5, 1.3), shaft_triad[2]) # simple wood peg
		b.box(Vector3(0.0, 20.6, 14.2), Vector3(1.5, 1.5, 1.5), twine)
		tip_v = Vector3(0.0, 20.6, 14.2)
	else:
		# Graceful 3-segment upward-arched sport / golden rod (thick enough to read crisply at 1px/V!)
		b.beam(Vector3(0.0, 2.8, 1.4), Vector3(0.0, 12.2, 6.2), Vector2(1.8, 1.8), shaft_triad[1])
		b.beam(Vector3(0.0, 12.2, 6.2), Vector3(0.0, 19.6, 10.8), Vector2(1.5, 1.5), shaft_triad[0])
		b.beam(Vector3(0.0, 19.6, 10.8), Vector3(0.0, 22.8, 15.2), Vector2(1.25, 1.25), brass_hi if is_golden else cream)
		# Crisp guide rings
		var guide_c := brass_hi if is_golden else iron
		b.box(Vector3(0.0, 8.6, 4.4), Vector3(1.4, 1.4, 1.3), guide_c)
		b.box(Vector3(0.0, 15.8, 8.4), Vector3(1.3, 1.3, 1.2), guide_c)
		b.box(Vector3(0.0, 21.2, 13.0), Vector3(1.2, 1.2, 1.1), guide_c)
		b.box(Vector3(0.0, 22.8, 15.2), Vector3(1.6, 1.6, 1.6), ruby if is_golden else coral)

		# Hanging spinning reel + side crank handle underneath grip
		var reel_c := brass_mid if is_golden else Color("#C8D2DE")
		var reel_trim := ruby if is_golden else brass_mid
		b.box(Vector3(0.0, 1.8, 2.8), Vector3(1.3, 2.4, 1.3), iron)
		b.voxel_oct_cyl(Vector3(0.0, -0.2, 3.3), 1.85, 2.2, reel_c)
		b.box(Vector3(0.0, -0.2, 3.3), Vector3(3.9, 0.9, 1.1), reel_trim)
		b.box(Vector3(2.4 * crank_sx, -0.2, 3.3), Vector3(1.3, 0.9, 0.9), iron)
		b.box(Vector3(2.8 * crank_sx, -1.4, 3.3), Vector3(1.0, 1.6, 1.0), grip_dk)

	data["anchor_name"] = "RodTipAnchor"
	data["anchor_pos"] = tip_v * V
	data["sub_node_name"] = "IdleLure"
	data["sub_mesh_name"] = "IdleLureMesh"
	data["sub_pos"] = tip_v * V

	var lb := VoxelMeshBuilder.new()
	lb.box(Vector3(0.0, -3.6, 0.0), Vector3(0.75, 7.2, 0.75), Color("#DCE6EE"))
	if is_flimsy:
		lb.box(Vector3(0.0, -7.8, 0.0), Vector3(2.0, 2.2, 2.0), Color("#C98F54"))
		lb.box(Vector3(0.0, -9.4, 0.0), Vector3(1.5, 1.4, 1.5), Color("#C45042"))
	elif is_golden:
		lb.box(Vector3(0.0, -8.2, 0.0), Vector3(3.4, 1.4, 1.4), brass_hi)
		lb.box(Vector3(0.0, -8.2, 0.0), Vector3(1.4, 3.4, 1.4), brass_hi)
		lb.box(Vector3(0.0, -8.2, 0.0), Vector3(1.8, 1.8, 1.8), ruby)
	else:
		lb.box(Vector3(0.0, -7.6, 0.0), Vector3(2.6, 1.5, 2.6), coral)
		lb.box(Vector3(0.0, -9.1, 0.0), Vector3(2.6, 1.5, 2.6), cream)
		lb.box(Vector3(0.0, -6.5, 0.0), Vector3(1.5, 0.8, 1.5), coral.lightened(0.14))
		lb.box(Vector3(0.0, -10.1, 0.0), Vector3(1.5, 0.7, 1.5), cream.darkened(0.10))
	data["sub_mesh"] = lb.commit_mesh()


# ==============================================================================
# 2. BUG NETS (flimsy wood hoop / standard octagonal mint hoop + deep sack / golden silk net)
# ==============================================================================
static func _build_bug_net(b: VoxelMeshBuilder, pid: String, paint_ramp: String) -> void:
	var is_flimsy := pid.ends_with("_flimsy")
	var is_golden := pid.ends_with("_golden")

	var shaft_c := Color("#AE824E") if is_flimsy else (Color("#E2AE34") if is_golden else Color("#C28A50"))
	var band_c := Color("#D6B67C") if is_flimsy else (Color("#CC3E4E") if is_golden else Color("#664028"))
	var hoop_triad := _paint_ramp_triad(
		paint_ramp if pid == "bug_net" else "",
		Color("#CCA064") if is_flimsy else (Color("#FAD868") if is_golden else Color("#6CCCA4")),
		Color("#9B7040") if is_flimsy else (Color("#DCA22A") if is_golden else Color("#409E7A")),
		Color("#6B4A28") if is_flimsy else (Color("#A46E18") if is_golden else Color("#2A6C54"))
	)
	var bag_hi := Color("#EADAC0") if is_flimsy else (Color("#FDF4D8") if is_golden else Color("#F6F1E6"))
	var bag_mid := Color("#D0BC96") if is_flimsy else (Color("#EBDAA8") if is_golden else Color("#DFD7C8"))
	var bag_dk := Color("#AE9874") if is_flimsy else (Color("#CFAF72") if is_golden else Color("#C0B6A6"))

	# Longer crisp handle centered around grip (0, 0, 0)
	b.box(Vector3(0.0, 4.0, 0.0), Vector3(1.75, 15.0, 1.75), shaft_c)
	b.box(Vector3(0.0, -3.5, 0.0), Vector3(2.1, 1.5, 2.1), band_c)
	b.box(Vector3(0.0, 0.0, 0.0), Vector3(2.1, 2.8, 2.1), band_c)
	b.box(Vector3(0.0, 6.2, 0.0), Vector3(2.0, 1.0, 2.0), band_c)
	b.box(Vector3(0.0, 11.4, 0.0), Vector3(2.5, 1.8, 2.5), Color("#D8B880") if is_flimsy else Color("#E4B23A"))
	if is_golden:
		b.box(Vector3(0.0, 11.4, 1.3), Vector3(1.3, 1.3, 0.9), Color("#CE384E"))

	# Bold open 3D octagonal voxel hoop centered at (0, 16.8, 1.0)
	var hoop_r := 4.4 if is_flimsy else 5.1
	var hoop_c := Vector3(0.0, 12.0 + hoop_r, 1.0)
	var u_ax := Vector3(1.0, 0.0, 0.0)
	var v_ax := Vector3(0.0, 0.93, 0.37).normalized()
	var n_ax := Vector3(0.0, -0.37, 0.93).normalized()
	var segs := 8
	for i in range(segs):
		var a0 := float(i) * TAU / float(segs)
		var a1 := float((i + 1) % segs) * TAU / float(segs)
		var p0 := hoop_c + (u_ax * cos(a0) + v_ax * sin(a0)) * hoop_r
		var p1 := hoop_c + (u_ax * cos(a1) + v_ax * sin(a1)) * hoop_r
		b.beam(p0, p1, Vector2(1.4, 1.4), hoop_triad[0] if sin(a0) > 0.2 else hoop_triad[1])

	# Recessed billowing tapered 3D cloth net bag behind the open hoop mouth!
	var bag_d1 := hoop_c - n_ax * 1.9 + Vector3(0.0, -0.4, 0.0)
	var bag_d2 := hoop_c - n_ax * 4.4 + Vector3(0.0, -1.3, 0.0)
	var bag_d3 := hoop_c - n_ax * 6.6 + Vector3(0.0, -2.2, 0.0)
	var r1 := hoop_r * 0.84
	var r2 := hoop_r * 0.65 if not is_flimsy else hoop_r * 0.54
	var r3 := hoop_r * 0.36
	b.rbox(bag_d1, Vector3(r1 * 1.72, r1 * 1.52, 2.3), Vector3(-20.0, 0.0, 0.0), bag_hi)
	b.rbox(bag_d2, Vector3(r2 * 1.70, r2 * 1.52, 2.5), Vector3(-14.0, 0.0, 0.0), bag_mid)
	b.rbox(bag_d3, Vector3(r3 * 1.65, r3 * 1.55, 2.3), Vector3(-8.0, 0.0, 0.0), bag_dk)
	if is_golden:
		b.rbox(bag_d2, Vector3(r2 * 1.82, 1.0, 2.65), Vector3(-14.0, 0.0, 0.0), Color("#E4B036"))


# ==============================================================================
# 3. AXES (flimsy lashed flint / stone beveled slate / iron bearded steel / golden royal crescent)
# ==============================================================================
static func _build_axe(b: VoxelMeshBuilder, pid: String, paint_ramp: String) -> void:
	var is_flimsy := pid.ends_with("_flimsy")
	var is_stone := pid.ends_with("_stone")
	var is_golden := pid.ends_with("_golden")

	var haft_c := Color("#B0804A") if is_flimsy else (Color("#824C32") if is_golden else Color("#BE8248"))
	var haft_dk := Color("#744E2C") if is_flimsy else (Color("#542E22") if is_golden else Color("#724428"))
	var wrap_triad := _paint_ramp_triad(
		paint_ramp if pid == "camp_axe_iron" else "",
		Color("#D8B882") if is_flimsy else (Color("#F09484") if pid == "camp_axe_iron" else Color("#C0804A")),
		Color("#BC9860") if is_flimsy else (Color("#D6564A") if pid == "camp_axe_iron" else Color("#945A34")),
		Color("#8A6B40") if is_flimsy else (Color("#9C3230") if pid == "camp_axe_iron" else Color("#663C24"))
	)

	# Longer athletic curved wooden haft (-4.2V pommel .. +15.2V crown)
	b.box(Vector3(0.0, -4.2, -0.3), Vector3(2.2, 1.5, 2.4), haft_dk)
	b.box(Vector3(0.0, -0.6, 0.0), Vector3(1.7, 6.0, 1.9), haft_c)
	b.box(Vector3(0.0, 0.0, 0.0), Vector3(2.0, 3.0, 2.15), wrap_triad[1])
	b.beam(Vector3(0.0, 2.2, 0.0), Vector3(0.0, 14.8, 0.4), Vector2(1.65, 1.85), haft_c)
	b.box(Vector3(0.0, 15.4, 0.4), Vector3(1.6, 1.3, 1.7), haft_dk)

	if is_flimsy:
		var flint_hi := Color("#D2CEC4")
		var flint_mid := Color("#A49E94")
		var flint_dk := Color("#78726A")
		b.box(Vector3(0.0, 12.2, 0.4), Vector3(2.4, 3.4, 2.6), wrap_triad[0])
		b.box(Vector3(0.0, 12.2, 2.8), Vector3(1.6, 3.4, 3.0), flint_mid)
		b.box(Vector3(0.0, 12.0, 5.0), Vector3(1.1, 4.4, 1.8), flint_hi)
		b.box(Vector3(0.0, 11.8, 6.2), Vector3(0.75, 5.0, 1.0), flint_hi.lightened(0.08))
		b.box(Vector3(0.0, 12.4, -1.3), Vector3(1.5, 2.4, 1.3), flint_dk)
	elif is_stone:
		var st_hi := Color("#929DAC")
		var st_mid := Color("#667080")
		var st_dk := Color("#464D5C")
		b.box(Vector3(0.0, 9.2, 0.3), Vector3(2.2, 1.5, 2.3), wrap_triad[1])
		b.box(Vector3(0.0, 12.2, 0.4), Vector3(2.6, 3.6, 2.8), st_dk)
		b.box(Vector3(0.0, 12.1, 3.0), Vector3(2.0, 4.8, 3.0), st_mid)
		b.box(Vector3(0.0, 12.0, 5.4), Vector3(1.3, 6.0, 1.8), st_hi)
		b.box(Vector3(0.0, 12.0, 6.6), Vector3(0.85, 6.6, 1.0), Color("#C2CCD8"))
		b.box(Vector3(0.0, 12.2, -1.5), Vector3(2.0, 2.8, 1.5), st_dk)
	elif is_golden:
		var g_hi := Color("#FAE078")
		var g_mid := Color("#E2A628")
		var g_dk := Color("#A86E18")
		var ruby := Color("#CE384E")
		b.box(Vector3(0.0, -4.4, -0.3), Vector3(2.4, 1.5, 2.5), g_mid)
		b.box(Vector3(0.0, 9.0, 0.3), Vector3(2.3, 1.6, 2.4), g_mid)
		b.box(Vector3(0.0, 12.4, 0.4), Vector3(2.5, 3.8, 2.8), g_dk)
		b.box(Vector3(0.0, 12.0, 3.1), Vector3(1.8, 5.2, 3.2), g_mid)
		b.box(Vector3(0.0, 11.8, 5.5), Vector3(1.25, 7.4, 1.8), g_hi)
		b.box(Vector3(0.0, 11.5, 6.8), Vector3(0.8, 8.6, 1.1), Color("#FFF4B2"))
		b.box(Vector3(0.0, 12.4, -1.7), Vector3(1.7, 3.0, 1.7), g_mid)
		b.box(Vector3(0.0, 12.0, 3.1), Vector3(2.3, 1.8, 1.8), ruby)
	else:
		# Iron Bearded Axe: rich blue-slate steel + coral collar + gleaming flared silver beard!
		var steel_dk := Color("#424E64")
		var steel_mid := Color("#6A7B96")
		var steel_hi := Color("#D6E4F2")
		b.box(Vector3(0.0, 9.0, 0.3), Vector3(2.2, 1.6, 2.3), wrap_triad[1])
		b.box(Vector3(0.0, 12.4, 0.4), Vector3(2.4, 3.6, 2.6), steel_dk)
		b.box(Vector3(0.0, 11.8, 3.0), Vector3(1.7, 5.0, 3.0), steel_mid)
		b.box(Vector3(0.0, 11.4, 5.3), Vector3(1.15, 6.8, 1.7), steel_mid.lightened(0.14))
		b.box(Vector3(0.0, 11.1, 6.5), Vector3(0.75, 7.6, 1.0), steel_hi)
		b.box(Vector3(0.0, 12.4, -1.5), Vector3(1.8, 2.8, 1.5), steel_dk)


# ==============================================================================
# 4. SHOVELS (flimsy wood paddle-spade / standard hollow D-handle + silver scoop / golden spade)
# ==============================================================================
static func _build_shovel(b: VoxelMeshBuilder, pid: String, paint_ramp: String) -> void:
	var is_flimsy := pid.ends_with("_flimsy")
	var is_golden := pid.ends_with("_golden")

	var shaft_c := Color("#B0824E") if is_flimsy else (Color("#824C32") if is_golden else Color("#C28A50"))
	var grip_triad := _paint_ramp_triad(
		paint_ramp if pid == "shovel" else "",
		Color("#D6AE74") if is_flimsy else (Color("#F7D458") if is_golden else Color("#F29280")),
		Color("#A67844") if is_flimsy else (Color("#DFA42B") if is_golden else Color("#D85648")),
		Color("#724C2A") if is_flimsy else (Color("#A66E18") if is_golden else Color("#9C3430"))
	)
	var blade_hi := Color("#CFA46A") if is_flimsy else (Color("#FAE078") if is_golden else Color("#D6E4F0"))
	var blade_mid := Color("#AE7E46") if is_flimsy else (Color("#E2A628") if is_golden else Color("#7486A0"))
	var blade_dk := Color("#7E542C") if is_flimsy else (Color("#A86E18") if is_golden else Color("#4A566E"))

	# Longer athletic shaft
	b.box(Vector3(0.0, 2.8, 0.0), Vector3(1.7, 12.8, 1.7), shaft_c)
	b.box(Vector3(0.0, 0.0, 0.0), Vector3(2.0, 2.4, 2.0), grip_triad[1])

	if is_flimsy:
		b.box(Vector3(0.0, -3.8, 0.0), Vector3(5.2, 1.5, 1.6), grip_triad[1])
		b.box(Vector3(0.0, 9.6, 0.1), Vector3(2.5, 1.6, 2.2), grip_triad[2])
		b.box(Vector3(0.0, 12.2, 0.2), Vector3(5.8, 4.4, 1.2), blade_mid)
		b.box(Vector3(0.0, 14.9, 0.2), Vector3(4.6, 1.6, 1.0), blade_hi)
		b.box(Vector3(0.0, 16.0, 0.2), Vector3(3.0, 1.1, 0.85), blade_hi)
	else:
		# Bold hollow 3D D-ring handle at butt (-Y)!
		b.box(Vector3(0.0, -3.8, 0.0), Vector3(2.5, 1.3, 1.9), grip_triad[2])
		b.box(Vector3(-2.1, -5.4, 0.0), Vector3(1.15, 3.3, 1.4), grip_triad[1])
		b.box(Vector3(2.1, -5.4, 0.0), Vector3(1.15, 3.3, 1.4), grip_triad[1])
		b.box(Vector3(0.0, -7.0, 0.0), Vector3(5.3, 1.35, 1.55), grip_triad[0])
		# Collar + wide foot shoulders + concave pointed shield blade!
		b.box(Vector3(0.0, 9.4, 0.1), Vector3(2.6, 2.1, 2.4), blade_dk)
		if is_golden:
			b.box(Vector3(0.0, 9.4, 1.35), Vector3(1.3, 1.3, 0.8), Color("#CE384E"))
		b.box(Vector3(0.0, 10.7, 0.3), Vector3(6.8, 1.2, 1.6), blade_dk)
		b.box(Vector3(0.0, 13.0, 0.1), Vector3(4.8, 4.0, 1.05), blade_mid)
		b.rbox(Vector3(-2.7, 12.8, 0.55), Vector3(1.6, 3.8, 1.0), Vector3(0.0, 22.0, 0.0), blade_mid)
		b.rbox(Vector3(2.7, 12.8, 0.55), Vector3(1.6, 3.8, 1.0), Vector3(0.0, -22.0, 0.0), blade_mid)
		b.box(Vector3(0.0, 15.5, 0.25), Vector3(5.0, 1.6, 0.95), blade_hi)
		b.box(Vector3(0.0, 16.9, 0.30), Vector3(3.2, 1.4, 0.85), blade_hi)
		b.box(Vector3(0.0, 17.9, 0.35), Vector3(1.6, 1.0, 0.75), blade_hi.lightened(0.08))


# ==============================================================================
# 5. WATERING CANS (flimsy wood stave / standard sky-blue enamel / golden royal fluted)
#    Origin (0, 0, 0) = EXACT TOP CARRYING HANDLE GRIP!
# ==============================================================================
static func _build_watering_can_data(data: Dictionary, b: VoxelMeshBuilder, pid: String, paint_ramp: String) -> void:
	var is_flimsy := pid.ends_with("_flimsy")
	var is_golden := pid.ends_with("_golden")

	var body_triad := _paint_ramp_triad(
		paint_ramp if pid == "watering_can" else "",
		Color("#CC9E66") if is_flimsy else (Color("#FAE078") if is_golden else Color("#72BFE2")),
		Color("#A67440") if is_flimsy else (Color("#E2A428") if is_golden else Color("#4896C0")),
		Color("#744A28") if is_flimsy else (Color("#A66E18") if is_golden else Color("#30688C"))
	)
	var rim_c := Color("#4C5364") if is_flimsy else (Color("#FAF0C4") if is_golden else Color("#F5EFE0"))
	var rose_c := Color("#8E6038") if is_flimsy else (Color("#F5CC58") if is_golden else Color("#DEAA38"))
	var rose_face := Color("#D6B882") if is_flimsy else Color("#F6ECD2")
	var handle_c := Color("#744A28") if is_flimsy else (Color("#C88E20") if is_golden else Color("#444E60"))

	# Top arched carrying handle RIGHT AT (0, 0, 0)
	b.box(Vector3(0.0, 0.0, -0.4), Vector3(1.35, 1.35, 5.2), handle_c)
	b.box(Vector3(0.0, -1.6, 2.2), Vector3(1.35, 2.6, 1.2), handle_c)
	b.box(Vector3(0.0, -1.8, -3.4), Vector3(1.35, 3.0, 1.2), handle_c)
	b.box(Vector3(0.0, -4.4, -4.4), Vector3(1.35, 4.4, 1.2), handle_c)
	b.box(Vector3(0.0, -6.2, -3.2), Vector3(1.35, 1.2, 2.4), handle_c)

	# Tank hanging below grip
	b.voxel_oct_cyl(Vector3(0.0, -5.0, 0.6), 3.1, 6.1, body_triad[1])
	b.voxel_oct_cyl(Vector3(0.0, -7.8, 0.6), 3.35, 0.95, body_triad[2] if not is_flimsy else rim_c)
	b.voxel_oct_cyl(Vector3(0.0, -2.1, 0.6), 3.25, 0.95, rim_c)
	b.box(Vector3(0.0, -1.85, -0.2), Vector3(3.4, 0.45, 2.6), Color("#365870"))
	if is_flimsy:
		b.voxel_oct_cyl(Vector3(0.0, -4.8, 0.6), 3.3, 0.85, rim_c)
	elif is_golden:
		b.box(Vector3(0.0, -5.0, 0.6), Vector3(6.6, 1.9, 1.9), Color("#CE384E"))
		b.box(Vector3(0.0, -5.0, 0.6), Vector3(6.8, 1.0, 1.0), Color("#F898A6"))
	else:
		b.box(Vector3(0.0, -4.8, 0.6), Vector3(6.4, 1.1, 2.9), body_triad[0])

	# Long angled spout + brass sprinkler rose
	var spout_p0 := Vector3(0.0, -6.0, 3.3)
	var spout_p1 := Vector3(0.0, -1.2, 9.0 if is_golden else 8.2)
	b.beam(spout_p0, spout_p1, Vector2(1.5, 1.5), body_triad[0])
	b.rbox(spout_p1 + Vector3(0.0, 0.5, 0.6), Vector3(3.0, 3.0, 1.7), Vector3(-36.0, 0.0, 0.0), rose_c)
	b.rbox(spout_p1 + Vector3(0.0, 1.0, 1.25), Vector3(3.4, 3.4, 0.75), Vector3(-36.0, 0.0, 0.0), rose_face)

	data["anchor_name"] = "SpoutTipAnchor"
	data["anchor_pos"] = (spout_p1 + Vector3(0.0, 1.2, 1.7)) * V


# ==============================================================================
# 6. VAULTING POLE
# ==============================================================================
static func _build_vault_pole(b: VoxelMeshBuilder, paint_ramp: String) -> void:
	var bam_hi := Color("#DEC06E")
	var bam_mid := Color("#BC9448")
	var bam_node := Color("#74502A")
	var brass := Color("#DFA834")
	var grip_triad := _paint_ramp_triad(paint_ramp, Color("#F49C88"), Color("#DA5A4A"), Color("#9E3630"))

	b.box(Vector3(0.0, 4.2, 0.0), Vector3(1.8, 28.5, 1.8), bam_mid)
	b.box(Vector3(0.0, 4.2, 0.45), Vector3(1.1, 28.0, 1.1), bam_hi)
	b.box(Vector3(0.0, 0.0, 0.0), Vector3(2.2, 4.6, 2.2), grip_triad[1])
	b.box(Vector3(0.0, 1.5, 0.0), Vector3(2.3, 0.75, 2.3), grip_triad[0])
	b.box(Vector3(0.0, -1.5, 0.0), Vector3(2.3, 0.75, 2.3), grip_triad[0])
	for ny in [-7.5, -3.5, 4.5, 9.5, 14.5]:
		b.box(Vector3(0.0, ny, 0.0), Vector3(2.15, 0.9, 2.15), bam_node)
	b.box(Vector3(0.0, -10.2, 0.0), Vector3(2.1, 1.6, 2.1), brass)
	b.box(Vector3(0.0, 18.6, 0.0), Vector3(2.1, 1.6, 2.1), brass)


# ==============================================================================
# 8. LADDER (wide twin cedar rails + 4 open honey-oak rungs + brass rivets)
# ==============================================================================
static func _build_ladder(b: VoxelMeshBuilder, hand_side: int = 1) -> void:
	var rail_c := Color("#9E6438")
	var rail_dk := Color("#6A4026")
	var rung_c := Color("#D8AA68")
	var brass := Color("#E2AE36")
	var out_sx: float = -1.0 if hand_side >= 0 else 1.0

	# Active hand grips inner rail at x=0; outer rail extends outward away from torso!
	for rx in [0.0, 6.8 * out_sx]:
		b.box(Vector3(rx, 4.5, 0.0), Vector3(1.5, 21.0, 1.6), rail_c)
		b.box(Vector3(rx, -6.0, 0.0), Vector3(1.6, 1.0, 1.7), rail_dk)
		b.box(Vector3(rx, 15.0, 0.0), Vector3(1.6, 1.0, 1.7), rail_dk)
	for ry in [-3.0, 1.8, 6.6, 11.4]:
		b.box(Vector3(3.4 * out_sx, ry, 0.0), Vector3(6.2, 1.25, 1.25), rung_c)
		b.box(Vector3(-0.85 * out_sx, ry, 0.0), Vector3(0.45, 0.85, 0.85), brass)
		b.box(Vector3(7.65 * out_sx, ry, 0.0), Vector3(0.45, 0.85, 0.85), brass)


# ==============================================================================
# 9. STAR WAND (mahogany-gold wand + big faceted 3D 5-point golden star + pastel ribbons + glow)
# ==============================================================================
static func _build_star_wand_data(data: Dictionary, b: VoxelMeshBuilder) -> void:
	var wand_c := Color("#744034")
	var gold_hi := Color("#FCE88A")
	var gold_mid := Color("#E8AE2E")
	var gold_dk := Color("#B47A1C")
	var rib_sky := Color("#7AC0EB")
	var rib_lav := Color("#B49AE8")

	b.box(Vector3(0.0, 3.0, 0.0), Vector3(1.6, 13.0, 1.6), wand_c)
	b.box(Vector3(0.0, -3.6, 0.0), Vector3(2.0, 1.5, 2.0), gold_mid)
	b.box(Vector3(0.0, 0.0, 0.0), Vector3(2.0, 2.6, 2.0), Color("#CE4456"))
	b.box(Vector3(0.0, 9.2, 0.0), Vector3(2.4, 1.4, 2.4), gold_mid)

	var sc := Vector3(0.0, 13.8, 0.0)
	b.box(sc, Vector3(4.0, 3.8, 2.4), gold_mid)
	b.box(sc, Vector3(2.4, 2.4, 3.0), gold_hi)
	b.box(sc + Vector3(0.0, 2.8, 0.0), Vector3(2.2, 2.1, 1.7), gold_mid)
	b.box(sc + Vector3(0.0, 4.4, 0.0), Vector3(1.3, 1.4, 1.2), gold_hi)
	for sx in [-1.0, 1.0]:
		b.box(sc + Vector3(sx * 2.8, 0.7, 0.0), Vector3(2.1, 2.0, 1.7), gold_mid)
		b.box(sc + Vector3(sx * 4.4, 0.9, 0.0), Vector3(1.3, 1.3, 1.2), gold_hi)
		b.box(sc + Vector3(sx * 1.9, -2.4, 0.0), Vector3(1.9, 2.0, 1.6), gold_mid)
		b.box(sc + Vector3(sx * 3.0, -3.7, 0.0), Vector3(1.3, 1.4, 1.2), gold_dk)

	b.rbox(Vector3(-1.5, 6.8, -0.5), Vector3(0.95, 3.8, 0.75), Vector3(8.0, 0.0, -18.0), rib_sky)
	b.rbox(Vector3(1.5, 6.5, 0.5), Vector3(0.95, 4.2, 0.75), Vector3(-8.0, 0.0, 18.0), rib_lav)

	data["anchor_name"] = "StarTipAnchor"
	data["anchor_pos"] = sc * V
	data["emissive_glow"] = true
	data["light"] = {
		"name": "StarWandGlow",
		"pos": sc * V,
		"color": Color("#FFE084"),
		"energy": 0.65,
		"range": 3.2,
		"on_sub": false,
	}


# ==============================================================================
# 10. SPRING FESTIVAL HANDHELD LANTERN
# ==============================================================================
static func _build_spring_lantern_data(data: Dictionary, b: VoxelMeshBuilder) -> void:
	var wood_dk := Color("#663C28")
	var gold := Color("#E8B234")
	var red_hi := Color("#EB4E42")
	var red_mid := Color("#C8302E")
	var red_dk := Color("#902024")
	var warm_core := Color("#FFE088")

	# Longer angled mahogany carrying pole extending high & outward (+Y, +Z) so lantern clears body cleanly!
	b.beam(Vector3(0.0, -2.0, -1.6), Vector3(0.0, 7.6, 8.0), Vector2(1.45, 1.45), wood_dk)
	b.box(Vector3(0.0, -2.0, -1.6), Vector3(1.8, 1.2, 1.2), gold)
	b.box(Vector3(0.0, 7.6, 8.2), Vector3(1.7, 1.5, 1.9), gold)

	var lb := VoxelMeshBuilder.new()
	lb.box(Vector3(0.0, -1.1, 0.0), Vector3(0.6, 2.2, 0.6), gold)
	lb.box(Vector3(0.0, -2.4, 0.0), Vector3(3.0, 1.0, 3.0), gold)
	lb.voxel_oct_cyl(Vector3(0.0, -5.2, 0.0), 3.0, 4.6, red_mid)
	lb.box(Vector3(0.0, -5.2, 0.0), Vector3(6.3, 2.6, 2.6), red_hi)
	lb.box(Vector3(0.0, -5.2, 0.0), Vector3(2.6, 2.6, 6.3), red_hi)
	lb.box(Vector3(0.0, -5.2, 0.0), Vector3(2.1, 2.1, 6.5), warm_core)
	lb.box(Vector3(0.0, -7.7, 0.0), Vector3(3.0, 1.0, 3.0), gold)
	lb.box(Vector3(0.0, -8.8, 0.0), Vector3(1.2, 1.4, 1.2), gold)
	lb.box(Vector3(0.0, -10.6, 0.0), Vector3(1.5, 2.5, 1.5), red_dk)

	data["sub_node_name"] = "LanternDrop"
	data["sub_mesh_name"] = "LanternBodyMesh"
	data["sub_pos"] = Vector3(0.0, 7.2, 8.2) * V
	data["sub_mesh"] = lb.commit_mesh()
	data["emissive_glow"] = true
	data["light"] = {
		"name": "SpringLanternGlow",
		"pos": Vector3(0.0, -5.2, 0.0) * V,
		"color": Color("#FFBE68"),
		"energy": 0.85,
		"range": 4.2,
		"on_sub": true,
	}


# ==============================================================================
# 11. GLOW LIGHTSTICK
# ==============================================================================
static func _build_glow_lightstick_data(data: Dictionary, b: VoxelMeshBuilder) -> void:
	var grip_c := Color("#464E62")
	var gold := Color("#E2AE36")
	var mint_core := Color("#D8FFF0")
	var mint_hi := Color("#62E6C2")
	var mint_mid := Color("#36B89A")

	b.box(Vector3(0.0, -0.6, 0.0), Vector3(2.0, 5.4, 2.0), grip_c)
	b.box(Vector3(0.0, -3.3, 0.0), Vector3(2.3, 1.1, 2.3), gold)
	b.box(Vector3(0.0, 2.3, 0.0), Vector3(2.5, 1.3, 2.5), gold)
	b.voxel_oct_cyl(Vector3(0.0, 7.8, 0.0), 1.65, 9.8, mint_mid)
	b.box(Vector3(0.0, 7.8, 0.0), Vector3(2.3, 9.2, 2.3), mint_hi)
	b.box(Vector3(0.0, 7.8, 0.0), Vector3(1.3, 8.4, 2.6), mint_core)
	b.box(Vector3(0.0, 13.1, 0.0), Vector3(2.1, 1.3, 2.1), mint_core)

	data["emissive_glow"] = true
	data["light"] = {
		"name": "LightstickGlow",
		"pos": Vector3(0.0, 8.0, 0.0) * V,
		"color": Color("#72F0CC"),
		"energy": 0.78,
		"range": 3.8,
		"on_sub": false,
	}


# ==============================================================================
# 12. PINWHEEL
# ==============================================================================
static func _build_pinwheel_data(data: Dictionary, b: VoxelMeshBuilder) -> void:
	var stick_c := Color("#BA864C")
	var brass := Color("#E2AE36")
	var blades: Array[Color] = [
		Color("#E25A4C"),
		Color("#EEBD3E"),
		Color("#50B48A"),
		Color("#5896CC"),
	]
	b.box(Vector3(0.0, 4.2, 0.0), Vector3(1.45, 13.6, 1.45), stick_c)
	b.box(Vector3(0.0, 10.8, 1.1), Vector3(1.7, 1.7, 1.5), brass)

	var rb := VoxelMeshBuilder.new()
	var dirs: Array[Vector2] = [Vector2(1.0, 1.0), Vector2(-1.0, 1.0), Vector2(-1.0, -1.0), Vector2(1.0, -1.0)]
	for i in range(4):
		var d := dirs[i]
		var blade_pos := Vector3(d.x * 2.3, d.y * 2.3, 0.25)
		rb.rbox(blade_pos, Vector3(3.7, 2.8, 0.8), Vector3(d.y * 14.0, -d.x * 16.0, float(i) * 90.0 + 18.0), blades[i])
		rb.rbox(Vector3(d.x * 1.2, d.y * 1.2, 0.7), Vector3(1.7, 1.5, 0.7), Vector3(0.0, 0.0, float(i) * 90.0), blades[i].lightened(0.14))
	data["sub_node_name"] = "PinwheelBlades"
	data["sub_mesh_name"] = "PinwheelBladesMesh"
	data["sub_pos"] = Vector3(0.0, 10.8, 1.2) * V
	data["sub_mesh"] = rb.commit_mesh()


# ==============================================================================
# 13. UCHIWA FAN
# ==============================================================================
static func _build_uchiwa_fan(b: VoxelMeshBuilder) -> void:
	var bam := Color("#C49454")
	var bam_dk := Color("#7E542E")
	var indigo := Color("#364F82")
	var cream := Color("#F6EFE0")
	var sun_red := Color("#DE4C42")
	var wave_sky := Color("#62A2D4")

	b.box(Vector3(0.0, 1.4, 0.0), Vector3(1.55, 8.0, 1.35), bam)
	b.box(Vector3(0.0, -2.5, 0.0), Vector3(1.75, 1.0, 1.55), bam_dk)
	var fc := Vector3(0.0, 9.2, 0.0)
	b.box(fc, Vector3(9.8, 5.6, 0.95), indigo)
	b.box(fc, Vector3(7.8, 8.2, 0.95), indigo)
	b.box(fc, Vector3(5.2, 9.4, 0.95), indigo)
	b.box(fc + Vector3(0.0, 0.2, 0.0), Vector3(8.0, 4.6, 1.1), cream)
	b.box(fc + Vector3(0.0, 0.2, 0.0), Vector3(6.0, 6.8, 1.1), cream)
	b.box(fc + Vector3(0.0, 1.2, 0.0), Vector3(3.0, 3.0, 1.25), sun_red)
	b.box(fc + Vector3(0.0, -1.5, 0.0), Vector3(7.0, 1.5, 1.25), wave_sky)
	b.box(fc + Vector3(0.0, -2.6, 0.0), Vector3(5.2, 1.1, 1.25), indigo)
	b.box(Vector3(0.0, 5.6, 0.0), Vector3(2.3, 1.7, 1.35), bam)


# ==============================================================================
# 14. MAGIC GIFT SACK
# ==============================================================================
static func _build_gift_sack(b: VoxelMeshBuilder) -> void:
	var red_hi := Color("#E2524A")
	var red_mid := Color("#BE3636")
	var red_dk := Color("#8A2226")
	var gold := Color("#E8B63A")
	var mint := Color("#62C29A")
	var cream := Color("#F6EFE0")

	b.box(Vector3(0.0, 0.0, 0.0), Vector3(2.6, 2.0, 2.6), red_dk)
	b.box(Vector3(0.0, 1.6, 0.0), Vector3(3.9, 1.9, 3.7), red_hi)
	b.rbox(Vector3(-1.1, 2.7, 0.4), Vector3(2.1, 2.1, 2.1), Vector3(10.0, 18.0, 14.0), mint)
	b.rbox(Vector3(1.2, 2.5, -0.4), Vector3(1.9, 1.9, 1.9), Vector3(-8.0, -22.0, -12.0), cream)
	b.box(Vector3(0.0, -0.2, 0.0), Vector3(3.1, 1.0, 3.1), gold)
	b.box(Vector3(-1.5, -0.2, 1.5), Vector3(1.7, 1.2, 0.85), gold)
	b.box(Vector3(1.5, -0.2, 1.5), Vector3(1.7, 1.2, 0.85), gold)
	b.voxel_oct_cyl(Vector3(0.0, -4.5, 0.0), 3.7, 6.4, red_mid)
	b.box(Vector3(0.0, -4.7, 0.0), Vector3(7.8, 4.3, 4.5), red_hi)
	b.box(Vector3(0.0, -7.4, 0.0), Vector3(5.8, 1.7, 5.6), red_dk)


# ==============================================================================
# 15. RAIN UMBRELLA / PARASOL (True 3D Voxel 8-Rib Plump Bell Dome + Open Walnut J-Handle)
#     Origin (0, 0, 0) = exact palm grip inside VoxelActorRig's 3D fist!
#     - Below palm: bold open-loop walnut J-hook handle + brass ferrule & tip cap
#     - Center axis: straight two-tone hardwood shaft + sliding brass runner + 8 radial stretchers
#     - Canopy: 16-facet (8-gore x 2 sub-facets) 5-ring plump bell dome with saturated 2-tone
#       palette gores, outer seam rib ridges, delicate scalloped cream piping border, watertight
#       3D rim lip, dark under-canopy lining, 8 under-ribs + walnut beads, and turned brass finial!
# ==============================================================================
static func _build_umbrella(b: VoxelMeshBuilder, cloth_ramp: String, hand_side: int = 1) -> void:
	var ramp_info := _get_palette_ramp_5(cloth_ramp if not cloth_ramp.strip_edges().is_empty() else "fabric_coral")
	var r_cols: Array = ramp_info["colors"] as Array
	var row_uv := Vector2(float(int(ramp_info.get("row", 22))) / 64.0, 0.5)
	var c0: Color = r_cols[0] as Color
	var c1: Color = r_cols[1] as Color
	var c2: Color = r_cols[2] as Color
	var c3: Color = r_cols[3] as Color
	var c4: Color = r_cols[4] as Color

	var handle_hi := Color("#C48A5C")
	var handle_mid := Color("#8E583A")
	var handle_dk := Color("#5E3828")
	var shaft_hi := Color("#A47252")
	var shaft_mid := Color("#744C38")
	var shaft_dk := Color("#4E332B")
	var brass_hi := Color("#FCE68E")
	var brass_mid := Color("#E2AE3A")
	var brass_dk := Color("#AE7C26")
	var strut_c := Color("#DEC290")

	var is_light_cream_ramp := cloth_ramp.strip_edges().to_lower() in ["fabric_cream", "wall_cream", "wall_butter"]
	var trim_hi := Color("#E4BC72") if is_light_cream_ramp else Color("#FAF3E4")
	var trim_mid := Color("#C99852") if is_light_cream_ramp else Color("#E8DEC8")
	var trim_lip := Color("#A87A42") if is_light_cream_ramp else Color("#CFC0AA")
	var trim_in := Color("#7E5836") if is_light_cream_ramp else Color("#94887C")

	# 1. Palm Grip + Brass Collar + Open-Loop Curved Walnut J-Hook Handle below fist (0, 0, 0)
	var hook_sx: float = -1.0 if hand_side >= 0 else 1.0
	var j_dir := Vector3(0.55 * hook_sx, 0.0, 0.835).normalized()

	b.box(Vector3(0.0, 0.45, 0.0), Vector3(1.92, 3.40, 1.92), handle_mid)
	b.box(Vector3(0.0, 0.45, 0.46), Vector3(1.15, 3.20, 1.08), handle_hi)
	b.box(Vector3(0.0, 2.45, 0.0), Vector3(2.36, 0.95, 2.36), brass_mid)

	var j0 := Vector3(0.0, -1.05, 0.0)
	var j1 := j_dir * 0.75 + Vector3(0.0, -3.45, 0.0)
	var j2 := j_dir * 2.55 + Vector3(0.0, -4.35, 0.0)
	var j3 := j_dir * 4.15 + Vector3(0.0, -2.75, 0.0)
	var j4 := j_dir * 4.30 + Vector3(0.0, -1.65, 0.0)
	b.beam(j0, j1, Vector2(1.88, 1.88), handle_mid)
	b.beam(j1, j2, Vector2(1.84, 1.84), handle_dk)
	b.beam(j2, j3, Vector2(1.78, 1.78), handle_hi)
	b.beam(j3, j4, Vector2(1.88, 1.88), brass_hi)

	# 2. Straight Solid Hardwood Shaft + Sliding Brass Runner (full-scale classic canopy proportions)
	var hub_y := 44.5
	b.box(Vector3(0.0, 23.6, 0.0), Vector3(1.44, 41.4, 1.44), shaft_mid)
	b.box(Vector3(0.0, 23.6, 0.32), Vector3(0.88, 41.0, 0.88), shaft_hi)
	b.box(Vector3(0.0, 34.0, 0.0), Vector3(2.15, 1.55, 2.15), brass_mid)
	b.box(Vector3(0.0, 33.1, 0.0), Vector3(1.80, 0.60, 1.80), shaft_dk)
	b.box(Vector3(0.0, hub_y - 1.25, 0.0), Vector3(2.26, 1.30, 2.26), shaft_dk)

	# 3. 16-Segment (8-Gore x 2 Sub-Facets) 5-Band Plump Bell Canopy Dome
	var hub_v := Vector3(0.0, hub_y, 0.0)
	var n_seg := 16
	var ang_off := PI / 8.0
	var base_r: Array[float] = [1.65, 7.20, 13.05, 18.10, 21.15, 22.65]
	var base_dy: Array[float] = [0.30, -0.60, -2.25, -4.75, -7.50, -9.45]

	var outer_grid: Array = []
	var inner_grid: Array = []
	for r_idx in range(6):
		var row_out: Array[Vector3] = []
		var row_in: Array[Vector3] = []
		for s in range(n_seg):
			var is_rib := (s % 2 == 0)
			var ang := ang_off + float(s) * TAU / float(n_seg)
			var dir_xz := Vector3(cos(ang), 0.0, sin(ang))
			var rr := base_r[r_idx]
			var yy := base_dy[r_idx]
			if r_idx in [2, 3, 4]:
				yy += 0.24 if is_rib else -0.14
			elif r_idx == 5:
				# Scalloped valence border: dips at the 8 rib tips, arches +1.30V up at gore centers!
				rr = 22.85 if is_rib else 21.90
				yy = -9.70 if is_rib else -8.40
			var p_out := (hub_v + dir_xz * rr + Vector3(0.0, yy, 0.0)) * V
			var r_in := maxf(1.20, rr - 0.68)
			var y_in := yy - 0.78
			var p_in := (hub_v + dir_xz * r_in + Vector3(0.0, y_in, 0.0)) * V
			row_out.append(p_out)
			row_in.append(p_in)
		outer_grid.append(row_out)
		inner_grid.append(row_in)

	for s in range(n_seg):
		var s_next := (s + 1) % n_seg
		var gore_idx := (s / 2) % 8
		var even_gore := (gore_idx % 2 == 0)
		var ang_mid := ang_off + (float(s) + 0.5) * TAU / float(n_seg)
		var out_hint_base := Vector3(cos(ang_mid) * 0.42, 1.0, sin(ang_mid) * 0.42).normalized()
		var in_hint_base := -out_hint_base

		for j in range(5):
			var u0: Vector3 = (outer_grid[j] as Array[Vector3])[s]
			var u1: Vector3 = (outer_grid[j] as Array[Vector3])[s_next]
			var w1: Vector3 = (outer_grid[j + 1] as Array[Vector3])[s_next]
			var w0: Vector3 = (outer_grid[j + 1] as Array[Vector3])[s]

			var col_out: Color
			if j == 4:
				col_out = trim_mid if even_gore else trim_hi
			elif j == 0:
				col_out = c2 if even_gore else c0.darkened(0.04)
			elif j == 1:
				col_out = c2.darkened(0.06) if even_gore else c1
			elif j == 2:
				col_out = c3.lightened(0.08) if even_gore else c1.darkened(0.04)
			else:
				col_out = c3 if even_gore else c2

			b.emit_faceted_quad(u0, w0, w1, u1, out_hint_base, col_out, row_uv)

			var iu0: Vector3 = (inner_grid[j] as Array[Vector3])[s]
			var iu1: Vector3 = (inner_grid[j] as Array[Vector3])[s_next]
			var iw1: Vector3 = (inner_grid[j + 1] as Array[Vector3])[s_next]
			var iw0: Vector3 = (inner_grid[j + 1] as Array[Vector3])[s]
			var col_in: Color = trim_in if j == 4 else (c4 if even_gore else c3)
			b.emit_faceted_quad(iu0, iu1, iw1, iw0, in_hint_base, col_in, row_uv)

		var rim_o0: Vector3 = (outer_grid[5] as Array[Vector3])[s]
		var rim_o1: Vector3 = (outer_grid[5] as Array[Vector3])[s_next]
		var rim_i1: Vector3 = (inner_grid[5] as Array[Vector3])[s_next]
		var rim_i0: Vector3 = (inner_grid[5] as Array[Vector3])[s]
		var rim_hint := Vector3(cos(ang_mid) * 0.75, -0.65, sin(ang_mid) * 0.75).normalized()
		b.emit_faceted_quad(rim_o0, rim_i0, rim_i1, rim_o1, rim_hint, trim_lip, row_uv)

	# 4. 8 Radial Stretcher Struts + Inner/Outer Rib Spines + 8 Turned Walnut & Brass Rib-Tip Beads
	var seam_ridge_c := c3.darkened(0.08)
	for g in range(8):
		var rib_s := g * 2
		var rib_ang := ang_off + float(rib_s) * TAU / float(n_seg)
		var dir_r := Vector3(cos(rib_ang), 0.0, sin(rib_ang))

		# Diagonal stretcher strut from sliding brass runner out to mid-dome hinge
		var st_p0 := dir_r * 0.90 + Vector3(0.0, 34.2, 0.0)
		var st_p1 := dir_r * 14.2 + Vector3(0.0, hub_y - 4.55, 0.0)
		b.beam(st_p0, st_p1, Vector2(0.76, 0.76), strut_c)
		b.box(st_p1, Vector3(1.08, 1.00, 1.08), brass_dk)

		# Under-canopy wooden rib spine
		var rb_mid := dir_r * 14.2 + Vector3(0.0, hub_y - 4.25, 0.0)
		var rb_tip := dir_r * 22.75 + Vector3(0.0, hub_y - 9.95, 0.0)
		b.beam(dir_r * 1.85 + Vector3(0.0, hub_y - 1.15, 0.0), rb_mid, Vector2(0.74, 0.74), shaft_mid)
		b.beam(rb_mid, rb_tip, Vector2(0.70, 0.70), shaft_mid)

		# Crisp outer rib seam spine along the dome curve so all 8 gores read sharply at 16px/m!
		var or1 := dir_r * 7.20 + Vector3(0.0, hub_y - 0.30, 0.0)
		var or2 := dir_r * 13.05 + Vector3(0.0, hub_y - 1.90, 0.0)
		var or3 := dir_r * 18.10 + Vector3(0.0, hub_y - 4.40, 0.0)
		var or4 := dir_r * 22.85 + Vector3(0.0, hub_y - 9.50, 0.0)
		b.beam(or1, or2, Vector2(0.54, 0.54), seam_ridge_c)
		b.beam(or2, or3, Vector2(0.54, 0.54), seam_ridge_c)
		b.beam(or3, or4, Vector2(0.52, 0.52), seam_ridge_c)

		# Turned walnut & brass ferrule bead at each of the 8 rib tips!
		b.box(dir_r * 23.20 + Vector3(0.0, hub_y - 9.85, 0.0), Vector3(1.24, 1.24, 1.24), handle_dk)
		b.box(dir_r * 23.75 + Vector3(0.0, hub_y - 10.05, 0.0), Vector3(0.86, 0.86, 0.86), brass_mid)

	# 5. Top Leather/Walnut Rosette Cap & Turned Brass Spire Finial
	b.voxel_oct_cyl(Vector3(0.0, hub_y + 0.40, 0.0), 2.05, 0.78, handle_dk)
	b.voxel_oct_cyl(Vector3(0.0, hub_y + 1.05, 0.0), 1.38, 0.78, brass_mid)
	b.box(Vector3(0.0, hub_y + 2.00, 0.0), Vector3(1.08, 1.45, 1.08), brass_hi)
	b.box(Vector3(0.0, hub_y + 2.95, 0.0), Vector3(1.36, 1.02, 1.36), brass_hi)
