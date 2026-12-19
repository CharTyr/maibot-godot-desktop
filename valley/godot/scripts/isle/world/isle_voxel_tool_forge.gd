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
	"slingshot", "slingshot_golden",
	"vault_pole", "ladder", "star_wand",
	"spring_lantern_hand", "glow_lightstick", "pinwheel", "uchiwa_fan", "gift_sack",
]


class VoxelMeshBuilder extends RefCounted:
	var st := SurfaceTool.new()
	var has_verts: bool = false

	func _init() -> void:
		st.begin(Mesh.PRIMITIVE_TRIANGLES)

	static func _safe(c: Color) -> Color:
		return Color(maxf(c.r, 0.14), maxf(c.g, 0.10), maxf(c.b, 0.11), 1.0)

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
		var d_long := radius_v * 2.0
		var d_short := radius_v * 1.38
		box(center_v, Vector3(d_long, height_v, d_short), col)
		box(center_v, Vector3(d_short, height_v, d_long), col)

	func commit_to(parent: Node3D, mat: Material, title: String) -> MeshInstance3D:
		if not has_verts:
			return null
		var mi := MeshInstance3D.new()
		mi.name = title
		mi.mesh = st.commit()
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
	if mat == null:
		return
	mat.set_shader_parameter("rig_world_origin", rig_world_origin)
	mat.set_shader_parameter("night_ambient_floor", night_ambient_floor)
	mat.set_shader_parameter("snap_to_pixel_grid", snap_to_pixel_grid)
	mat.set_shader_parameter("swim_waterline_uv", swim_waterline_uv)
	mat.set_shader_parameter("swim_waterline_world_y", swim_waterline_world_y)
	mat.set_shader_parameter("swim_submerge_mix", swim_submerge_mix)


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
	## Per-tool hand-attachment posture specification used by ValleyResidentActor:
	##   mode:
	##     "carry" -> origin pinned to 3D voxel fist; shaft held proudly upward & leaned outward
	##                away from head/hair so the FULL silhouette reads clearly in front, side & back views!
	##     "hang"  -> origin pinned to 3D voxel fist; stays gravity-upright aligned to character yaw
	##                (watering cans, gift sack, spring lantern)
	##     "rod"   -> origin pinned to 3D voxel fist; high arched carry in idle/walk + water-aimed fishing choreography
	##   rot_deg: (pitch_fwd_deg, yaw_side_deg, roll_outward_deg)
	##            Note: positive roll_outward_deg leans +Y outward away from character's torso/head!
	var pid := prop_id.strip_edges().to_lower()
	if pid.begins_with("fishing_rod"):
		return {"mode": "rod", "rot_deg": Vector3(-6.0, 38.0, 14.0), "grip_nudge_v": Vector3(0.0, 0.0, 0.2)}
	if pid.begins_with("watering_can"):
		return {"mode": "hang", "rot_deg": Vector3(4.0, 48.0, 0.0), "grip_nudge_v": Vector3(0.4, -0.3, 0.4)}
	if pid == "gift_sack":
		return {"mode": "hang", "rot_deg": Vector3(0.0, 20.0, 0.0), "grip_nudge_v": Vector3(0.5, -0.3, 0.3)}
	if pid == "spring_lantern_hand":
		return {"mode": "hang", "rot_deg": Vector3(6.0, 52.0, 0.0), "grip_nudge_v": Vector3(0.3, 0.2, 0.4)}
	if pid.begins_with("bug_net"):
		return {"mode": "carry", "rot_deg": Vector3(14.0, 34.0, 26.0), "grip_nudge_v": Vector3(0.2, 0.0, 0.2)}
	if pid.begins_with("camp_axe"):
		return {"mode": "carry", "rot_deg": Vector3(14.0, 58.0, 24.0), "grip_nudge_v": Vector3(0.2, 0.0, 0.2)}
	if pid.begins_with("shovel"):
		return {"mode": "carry", "rot_deg": Vector3(14.0, 26.0, 24.0), "grip_nudge_v": Vector3(0.2, 0.0, 0.2)}
	if pid.begins_with("slingshot"):
		return {"mode": "carry", "rot_deg": Vector3(16.0, -14.0, 22.0), "grip_nudge_v": Vector3(0.3, 0.0, 0.3)}
	if pid == "vault_pole":
		return {"mode": "carry", "rot_deg": Vector3(12.0, 18.0, 20.0), "grip_nudge_v": Vector3(0.3, 0.0, 0.2)}
	if pid == "ladder":
		return {"mode": "carry", "rot_deg": Vector3(8.0, 22.0, 14.0), "grip_nudge_v": Vector3(1.0, 0.0, 0.2)}
	if pid in ["star_wand", "glow_lightstick", "pinwheel", "uchiwa_fan"]:
		return {"mode": "carry", "rot_deg": Vector3(12.0, 12.0, 24.0), "grip_nudge_v": Vector3(0.2, 0.0, 0.2)}
	return {"mode": "carry", "rot_deg": Vector3(14.0, 24.0, 22.0), "grip_nudge_v": Vector3.ZERO}


static func build_voxel_tool(prop_id: String, paint_ramp: String = "") -> Node3D:
	var pid := prop_id.strip_edges().to_lower()
	if not has_voxel_tool(pid):
		return null

	var root := Node3D.new()
	root.name = "VoxelTool_%s" % pid
	var mat := _make_voxel_mat()
	var b := VoxelMeshBuilder.new()

	match pid:
		"fishing_rod_flimsy", "fishing_rod", "fishing_rod_golden":
			_build_fishing_rod(root, b, mat, pid, paint_ramp)
		"bug_net_flimsy", "bug_net", "bug_net_golden":
			_build_bug_net(b, pid, paint_ramp)
		"camp_axe_flimsy", "camp_axe_stone", "camp_axe_iron", "camp_axe_golden":
			_build_axe(b, pid, paint_ramp)
		"shovel_flimsy", "shovel", "shovel_golden":
			_build_shovel(b, pid, paint_ramp)
		"watering_can_flimsy", "watering_can", "watering_can_golden":
			_build_watering_can(root, b, pid, paint_ramp)
		"slingshot", "slingshot_golden":
			_build_slingshot(root, b, pid, paint_ramp)
		"vault_pole":
			_build_vault_pole(b, paint_ramp)
		"ladder":
			_build_ladder(b)
		"star_wand":
			_build_star_wand(root, b)
		"spring_lantern_hand":
			_build_spring_lantern(root, b, mat)
		"glow_lightstick":
			_build_glow_lightstick(root, b)
		"pinwheel":
			_build_pinwheel(root, b, mat)
		"uchiwa_fan":
			_build_uchiwa_fan(b)
		"gift_sack":
			_build_gift_sack(b)

	b.commit_to(root, mat, "ToolVoxelMesh")
	root.set_meta("prop_id", pid)
	root.set_meta("voxel_tool_3d", true)
	root.set_meta("voxel_tool_mat", mat)
	return root


# ==============================================================================
# 1. FISHING RODS (flimsy rustic branch / standard cobalt sport + reel / golden star rod)
#    Origin (0, 0, 0) = palm grip! Arches HIGH upward & forward (+Y, +Z) so full arch + bobber
#    read clearly in front, side & back views AND RodTipAnchor projects > 1.5m out!
# ==============================================================================
static func _build_fishing_rod(root: Node3D, b: VoxelMeshBuilder, mat: ShaderMaterial, pid: String, paint_ramp: String) -> void:
	var is_flimsy := pid.ends_with("_flimsy")
	var is_golden := pid.ends_with("_golden")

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
		b.box(Vector3(2.4, -0.2, 3.3), Vector3(1.3, 0.9, 0.9), iron)
		b.box(Vector3(2.8, -1.4, 3.3), Vector3(1.0, 1.6, 1.0), grip_dk)

	var tip_anchor := Node3D.new()
	tip_anchor.name = "RodTipAnchor"
	tip_anchor.position = tip_v * V
	root.add_child(tip_anchor)

	var idle_lure := Node3D.new()
	idle_lure.name = "IdleLure"
	idle_lure.position = tip_v * V
	root.add_child(idle_lure)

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
	lb.commit_to(idle_lure, mat, "IdleLureMesh")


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
static func _build_watering_can(root: Node3D, b: VoxelMeshBuilder, pid: String, paint_ramp: String) -> void:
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

	var spout_anchor := Node3D.new()
	spout_anchor.name = "SpoutTipAnchor"
	spout_anchor.position = (spout_p1 + Vector3(0.0, 1.2, 1.7)) * V
	root.add_child(spout_anchor)


# ==============================================================================
# 6. SLINGSHOTS (standard walnut Y-fork + coral elastic / golden winged fork + ruby)
# ==============================================================================
static func _build_slingshot(root: Node3D, b: VoxelMeshBuilder, pid: String, paint_ramp: String) -> void:
	var is_golden := pid.ends_with("_golden")
	var wood_hi := Color("#F9D86A") if is_golden else Color("#BE884C")
	var wood_mid := Color("#DFA42B") if is_golden else Color("#925E36")
	var wood_dk := Color("#A46E18") if is_golden else Color("#643E26")
	var grip_triad := _paint_ramp_triad(
		paint_ramp if pid == "slingshot" else "",
		Color("#F28894") if is_golden else Color("#72CEA8"),
		Color("#CE384E") if is_golden else Color("#429C80"),
		Color("#8E2434") if is_golden else Color("#2A6856")
	)
	var band_c := Color("#ECC456") if is_golden else Color("#DF5648")
	var pouch_c := Color("#7E3C30") if is_golden else Color("#643E2A")

	b.box(Vector3(0.0, 0.4, 0.0), Vector3(1.9, 6.8, 1.9), wood_mid)
	b.box(Vector3(0.0, -3.1, 0.0), Vector3(2.2, 1.3, 2.2), wood_dk)
	b.box(Vector3(0.0, 0.0, 0.0), Vector3(2.2, 3.4, 2.2), grip_triad[1])
	b.box(Vector3(0.0, 4.2, 0.0), Vector3(3.0, 1.7, 1.9), wood_mid)
	if is_golden:
		b.box(Vector3(0.0, 4.2, 0.95), Vector3(1.5, 1.5, 0.85), Color("#CE384E"))
	for sx in [-1.0, 1.0]:
		b.beam(Vector3(sx * 1.0, 4.4, 0.0), Vector3(sx * 4.0, 8.8, 0.2), Vector2(1.55, 1.55), wood_hi)
		b.beam(Vector3(sx * 4.0, 8.8, 0.2), Vector3(sx * 4.4, 11.8, 0.2), Vector2(1.45, 1.45), wood_mid)
		b.box(Vector3(sx * 4.4, 12.0, 0.2), Vector3(1.7, 1.2, 1.7), grip_triad[1])
		if is_golden:
			b.box(Vector3(sx * 5.4, 10.8, 0.2), Vector3(1.3, 2.2, 1.0), wood_hi)
		b.beam(Vector3(sx * 4.2, 11.6, 0.0), Vector3(sx * 1.0, 8.8, -3.6), Vector2(0.85, 0.85), band_c)
	b.box(Vector3(0.0, 8.6, -3.8), Vector3(2.6, 1.9, 1.2), pouch_c)

	var fork_anchor := Node3D.new()
	fork_anchor.name = "ForkTipAnchor"
	fork_anchor.position = Vector3(0.0, 10.6, 0.4) * V
	root.add_child(fork_anchor)


# ==============================================================================
# 7. VAULTING POLE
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
static func _build_ladder(b: VoxelMeshBuilder) -> void:
	var rail_c := Color("#9E6438")
	var rail_dk := Color("#6A4026")
	var rung_c := Color("#D8AA68")
	var brass := Color("#E2AE36")

	# Right hand grips inner rail at x=0; outer rail extends outward to x=-6.8 so ladder clears the torso!
	for rx in [0.0, -6.8]:
		b.box(Vector3(rx, 4.5, 0.0), Vector3(1.5, 21.0, 1.6), rail_c)
		b.box(Vector3(rx, -6.0, 0.0), Vector3(1.6, 1.0, 1.7), rail_dk)
		b.box(Vector3(rx, 15.0, 0.0), Vector3(1.6, 1.0, 1.7), rail_dk)
	for ry in [-3.0, 1.8, 6.6, 11.4]:
		b.box(Vector3(-3.4, ry, 0.0), Vector3(6.2, 1.25, 1.25), rung_c)
		b.box(Vector3(0.85, ry, 0.0), Vector3(0.45, 0.85, 0.85), brass)
		b.box(Vector3(-7.65, ry, 0.0), Vector3(0.45, 0.85, 0.85), brass)


# ==============================================================================
# 9. STAR WAND (mahogany-gold wand + big faceted 3D 5-point golden star + pastel ribbons + glow)
# ==============================================================================
static func _build_star_wand(root: Node3D, b: VoxelMeshBuilder) -> void:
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

	var star_anchor := Node3D.new()
	star_anchor.name = "StarTipAnchor"
	star_anchor.position = sc * V
	root.add_child(star_anchor)

	var glow := OmniLight3D.new()
	glow.name = "StarWandGlow"
	glow.position = sc * V
	glow.light_color = Color("#FFE084")
	glow.light_energy = 0.65
	glow.omni_range = 3.2
	glow.shadow_enabled = false
	root.add_child(glow)
	root.set_meta("emissive_glow", true)


# ==============================================================================
# 10. SPRING FESTIVAL HANDHELD LANTERN
# ==============================================================================
static func _build_spring_lantern(root: Node3D, b: VoxelMeshBuilder, mat: ShaderMaterial) -> void:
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

	var drop := Node3D.new()
	drop.name = "LanternDrop"
	drop.position = Vector3(0.0, 7.2, 8.2) * V
	root.add_child(drop)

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
	lb.commit_to(drop, mat, "LanternBodyMesh")

	var light := OmniLight3D.new()
	light.name = "SpringLanternGlow"
	light.position = Vector3(0.0, -5.2, 0.0) * V
	light.light_color = Color("#FFBE68")
	light.light_energy = 0.85
	light.omni_range = 4.2
	light.shadow_enabled = false
	drop.add_child(light)
	root.set_meta("emissive_glow", true)


# ==============================================================================
# 11. GLOW LIGHTSTICK
# ==============================================================================
static func _build_glow_lightstick(root: Node3D, b: VoxelMeshBuilder) -> void:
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

	var glow := OmniLight3D.new()
	glow.name = "LightstickGlow"
	glow.position = Vector3(0.0, 8.0, 0.0) * V
	glow.light_color = Color("#72F0CC")
	glow.light_energy = 0.78
	glow.omni_range = 3.8
	glow.shadow_enabled = false
	root.add_child(glow)
	root.set_meta("emissive_glow", true)


# ==============================================================================
# 12. PINWHEEL
# ==============================================================================
static func _build_pinwheel(root: Node3D, b: VoxelMeshBuilder, mat: ShaderMaterial) -> void:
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

	# Separate rotating sub-node so the 4 origami blades genuinely spin in the breeze & on use!
	var rotor := Node3D.new()
	rotor.name = "PinwheelBlades"
	rotor.position = Vector3(0.0, 10.8, 1.2) * V
	root.add_child(rotor)

	var rb := VoxelMeshBuilder.new()
	var dirs: Array[Vector2] = [Vector2(1.0, 1.0), Vector2(-1.0, 1.0), Vector2(-1.0, -1.0), Vector2(1.0, -1.0)]
	for i in range(4):
		var d := dirs[i]
		var blade_pos := Vector3(d.x * 2.3, d.y * 2.3, 0.25)
		rb.rbox(blade_pos, Vector3(3.7, 2.8, 0.8), Vector3(d.y * 14.0, -d.x * 16.0, float(i) * 90.0 + 18.0), blades[i])
		rb.rbox(Vector3(d.x * 1.2, d.y * 1.2, 0.7), Vector3(1.7, 1.5, 0.7), Vector3(0.0, 0.0, float(i) * 90.0), blades[i].lightened(0.14))
	rb.commit_to(rotor, mat, "PinwheelBladesMesh")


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
