extends RefCounted
class_name IsleBugGenerator
## Procedural 3D animated bug forge for MaiValley ACNH.
## Generates unmistakable sculpted low-poly 3D insects for ALL 8 mesh archetypes
## (butterfly, bee, mantis, beetle, dragonfly, firefly, cicada, spider)
## with named LeftWing / RightWing / GlowTail pivots so BOTH live 3D world bugs
## AND IsleItemThumbBaker pocket/Critterpedia thumbnails share identical 3D craftsmanship!

static func build_bug_node(bug_def: Dictionary, for_thumbnail: bool = false) -> Node3D:
	var root := Node3D.new()
	var bid := String(bug_def.get("id", "bug"))
	var kind := String(bug_def.get("mesh_kind", "butterfly"))
	root.name = "Bug_%s" % bid
	var c_main := _safe_col(Color.html(String(bug_def.get("color", "#EED264"))))
	var c_acc := _safe_col(Color.html(String(bug_def.get("accent", "#422A2D"))))
	var sc := 1.0 if for_thumbnail else 0.56

	match kind:
		"butterfly":
			_build_butterfly(root, c_main, c_acc)
		"bee":
			_build_bee(root, c_main, c_acc)
		"mantis":
			_build_mantis(root, c_main, c_acc)
		"dragonfly":
			_build_dragonfly(root, c_main, c_acc)
		"firefly":
			_build_firefly(root, c_main, c_acc)
		"cicada":
			_build_cicada(root, c_main, c_acc)
		"spider":
			_build_spider(root, c_main, c_acc)
		_:
			_build_beetle(root, c_main, c_acc, bid)

	root.scale = Vector3.ONE * sc
	root.set_meta("mesh_kind", kind)
	return root


static func animate_bug(node: Node3D, t: float, phase: float = 0.0) -> void:
	if node == null or not is_instance_valid(node):
		return
	var kind := String(node.get_meta("mesh_kind", "butterfly"))
	var lw := node.get_node_or_null("LeftWing") as Node3D
	var rw := node.get_node_or_null("RightWing") as Node3D
	if kind == "butterfly":
		var ang := sin(t * 11.0 + phase) * 0.68
		if lw != null: lw.rotation.z = ang
		if rw != null: rw.rotation.z = -ang
	elif kind == "bee" or kind == "dragonfly" or kind == "firefly":
		var ang := sin(t * 28.0 + phase) * 0.42
		if lw != null: lw.rotation.z = ang
		if rw != null: rw.rotation.z = -ang
		var glow := node.get_node_or_null("GlowTail") as MeshInstance3D
		if glow != null and glow.material_override is StandardMaterial3D:
			var pulse := 0.72 + 0.28 * sin(t * 4.5 + phase)
			(glow.material_override as StandardMaterial3D).albedo_color = Color(0.92 * pulse, 0.98 * pulse, 0.46 * pulse)


static func _build_butterfly(root: Node3D, main_c: Color, acc_c: Color) -> void:
	_add_box(root, Vector3(0.0, 0.22, 0.0), Vector3(0.11, 0.11, 0.46), acc_c)
	_add_box(root, Vector3(-0.07, 0.30, 0.24), Vector3(0.04, 0.14, 0.04), acc_c, Vector3(0.4, 0.0, 0.35))
	_add_box(root, Vector3(0.07, 0.30, 0.24), Vector3(0.04, 0.14, 0.04), acc_c, Vector3(0.4, 0.0, -0.35))
	var lw := Node3D.new(); lw.name = "LeftWing"; lw.position = Vector3(-0.04, 0.24, 0.0); root.add_child(lw)
	var rw := Node3D.new(); rw.name = "RightWing"; rw.position = Vector3(0.04, 0.24, 0.0); root.add_child(rw)
	# Upper & lower articulated pixel wings with contrasting vein borders
	_add_box(lw, Vector3(-0.26, 0.04, 0.09), Vector3(0.46, 0.05, 0.32), main_c, Vector3(0.0, 0.18, 0.25))
	_add_box(lw, Vector3(-0.20, 0.02, -0.15), Vector3(0.32, 0.04, 0.24), main_c, Vector3(0.0, -0.15, 0.18))
	_add_box(lw, Vector3(-0.34, 0.06, 0.10), Vector3(0.16, 0.06, 0.14), acc_c, Vector3(0.0, 0.18, 0.25))
	_add_box(rw, Vector3(0.26, 0.04, 0.09), Vector3(0.46, 0.05, 0.32), main_c, Vector3(0.0, -0.18, -0.25))
	_add_box(rw, Vector3(0.20, 0.02, -0.15), Vector3(0.32, 0.04, 0.24), main_c, Vector3(0.0, 0.15, -0.18))
	_add_box(rw, Vector3(0.34, 0.06, 0.10), Vector3(0.16, 0.06, 0.14), acc_c, Vector3(0.0, -0.18, -0.25))


static func _build_bee(root: Node3D, main_c: Color, acc_c: Color) -> void:
	_add_sphere(root, Vector3(0.0, 0.22, 0.0), 0.22, main_c)
	_add_box(root, Vector3(0.0, 0.22, 0.06), Vector3(0.42, 0.36, 0.09), acc_c)
	_add_box(root, Vector3(0.0, 0.22, -0.10), Vector3(0.38, 0.32, 0.09), acc_c)
	var lw := Node3D.new(); lw.name = "LeftWing"; lw.position = Vector3(-0.10, 0.38, 0.02); root.add_child(lw)
	var rw := Node3D.new(); rw.name = "RightWing"; rw.position = Vector3(0.10, 0.38, 0.02); root.add_child(rw)
	_add_box(lw, Vector3(-0.20, 0.02, -0.04), Vector3(0.36, 0.04, 0.18), Color("#F2F4EE"), Vector3(0.0, 0.25, 0.22))
	_add_box(rw, Vector3(0.20, 0.02, -0.04), Vector3(0.36, 0.04, 0.18), Color("#F2F4EE"), Vector3(0.0, -0.25, -0.22))


static func _build_dragonfly(root: Node3D, main_c: Color, acc_c: Color) -> void:
	_add_box(root, Vector3(0.0, 0.22, -0.08), Vector3(0.10, 0.10, 0.86), main_c)
	_add_box(root, Vector3(0.0, 0.24, 0.26), Vector3(0.18, 0.16, 0.22), acc_c)
	_add_sphere(root, Vector3(0.0, 0.26, 0.40), 0.10, main_c)
	var lw := Node3D.new(); lw.name = "LeftWing"; lw.position = Vector3(-0.06, 0.28, 0.16); root.add_child(lw)
	var rw := Node3D.new(); rw.name = "RightWing"; rw.position = Vector3(0.06, 0.28, 0.16); root.add_child(rw)
	_add_box(lw, Vector3(-0.34, 0.0, 0.05), Vector3(0.64, 0.03, 0.12), Color("#E6F2F4"))
	_add_box(lw, Vector3(-0.30, -0.01, -0.10), Vector3(0.56, 0.03, 0.10), Color("#DCEAEF"))
	_add_box(rw, Vector3(0.34, 0.0, 0.05), Vector3(0.64, 0.03, 0.12), Color("#E6F2F4"))
	_add_box(rw, Vector3(0.30, -0.01, -0.10), Vector3(0.56, 0.03, 0.10), Color("#DCEAEF"))


static func _build_firefly(root: Node3D, main_c: Color, acc_c: Color) -> void:
	_add_box(root, Vector3(0.0, 0.22, 0.08), Vector3(0.18, 0.14, 0.34), acc_c)
	var glow := _add_sphere(root, Vector3(0.0, 0.20, -0.18), 0.16, main_c, true)
	glow.name = "GlowTail"
	var lw := Node3D.new(); lw.name = "LeftWing"; lw.position = Vector3(-0.08, 0.28, 0.08); root.add_child(lw)
	var rw := Node3D.new(); rw.name = "RightWing"; rw.position = Vector3(0.08, 0.28, 0.08); root.add_child(rw)
	_add_box(lw, Vector3(-0.18, 0.02, -0.04), Vector3(0.30, 0.03, 0.14), Color("#DCE4C8"), Vector3(0.0, 0.2, 0.2))
	_add_box(rw, Vector3(0.18, 0.02, -0.04), Vector3(0.30, 0.03, 0.14), Color("#DCE4C8"), Vector3(0.0, -0.2, -0.2))


static func _build_mantis(root: Node3D, main_c: Color, acc_c: Color) -> void:
	_add_box(root, Vector3(0.0, 0.20, -0.12), Vector3(0.18, 0.14, 0.44), main_c)
	_add_box(root, Vector3(0.0, 0.36, 0.16), Vector3(0.10, 0.32, 0.10), acc_c, Vector3(0.45, 0.0, 0.0))
	_add_box(root, Vector3(0.0, 0.50, 0.28), Vector3(0.22, 0.12, 0.12), main_c)
	_add_box(root, Vector3(-0.14, 0.32, 0.34), Vector3(0.06, 0.24, 0.06), acc_c, Vector3(-0.55, 0.0, 0.25))
	_add_box(root, Vector3(0.14, 0.32, 0.34), Vector3(0.06, 0.24, 0.06), acc_c, Vector3(-0.55, 0.0, -0.25))


static func _build_cicada(root: Node3D, main_c: Color, acc_c: Color) -> void:
	_add_box(root, Vector3(0.0, 0.20, 0.0), Vector3(0.26, 0.18, 0.54), main_c)
	_add_box(root, Vector3(-0.16, 0.22, -0.06), Vector3(0.16, 0.05, 0.58), acc_c, Vector3(0.0, 0.12, 0.32))
	_add_box(root, Vector3(0.16, 0.22, -0.06), Vector3(0.16, 0.05, 0.58), acc_c, Vector3(0.0, -0.12, -0.32))


static func _build_spider(root: Node3D, main_c: Color, acc_c: Color) -> void:
	_add_sphere(root, Vector3(0.0, 0.22, -0.12), 0.22, main_c)
	_add_sphere(root, Vector3(0.0, 0.20, 0.14), 0.15, acc_c)
	for i in range(4):
		var z_off := -0.14 + float(i) * 0.11
		var rot_y := (float(i) - 1.5) * 0.28
		_add_box(root, Vector3(-0.28, 0.14, z_off), Vector3(0.36, 0.06, 0.06), main_c, Vector3(0.0, rot_y, 0.35))
		_add_box(root, Vector3(0.28, 0.14, z_off), Vector3(0.36, 0.06, 0.06), main_c, Vector3(0.0, -rot_y, -0.35))


static func _build_beetle(root: Node3D, main_c: Color, acc_c: Color, bid: String) -> void:
	_add_sphere(root, Vector3(0.0, 0.22, -0.04), 0.26, main_c)
	_add_box(root, Vector3(0.0, 0.22, 0.20), Vector3(0.24, 0.18, 0.18), acc_c)
	if "stag" in bid:
		_add_box(root, Vector3(-0.10, 0.24, 0.40), Vector3(0.07, 0.06, 0.28), main_c, Vector3(0.0, 0.28, 0.0))
		_add_box(root, Vector3(0.10, 0.24, 0.40), Vector3(0.07, 0.06, 0.28), main_c, Vector3(0.0, -0.28, 0.0))
	elif "dynastid" in bid:
		_add_box(root, Vector3(0.0, 0.34, 0.38), Vector3(0.08, 0.26, 0.08), main_c, Vector3(-0.55, 0.0, 0.0))
	elif "ladybug" in bid:
		_add_sphere(root, Vector3(-0.12, 0.36, -0.04), 0.06, acc_c)
		_add_sphere(root, Vector3(0.12, 0.36, -0.04), 0.06, acc_c)
		_add_sphere(root, Vector3(0.0, 0.38, -0.16), 0.06, acc_c)
	for sx in [-0.24, 0.24]:
		for sz in [-0.12, 0.04, 0.18]:
			_add_box(root, Vector3(sx, 0.10, sz), Vector3(0.18, 0.05, 0.05), acc_c)


static func _safe_col(c: Color) -> Color:
	return Color(maxf(c.r, 0.15), maxf(c.g, 0.11), maxf(c.b, 0.11), c.a)


static func _add_box(parent: Node3D, pos: Vector3, sz: Vector3, col: Color, rot: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = sz
	mi.mesh = bm
	mi.position = pos
	mi.rotation = rot
	var m := StandardMaterial3D.new()
	m.albedo_color = _safe_col(col)
	m.roughness = 0.85
	mi.material_override = m
	parent.add_child(mi)
	return mi


static func _add_sphere(parent: Node3D, pos: Vector3, r: float, col: Color, emissive: bool = false) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = r
	sm.height = r * 2.0
	sm.radial_segments = 10
	sm.rings = 6
	mi.mesh = sm
	mi.position = pos
	var m := StandardMaterial3D.new()
	m.albedo_color = _safe_col(col)
	m.roughness = 0.82
	if emissive:
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mi.material_override = m
	parent.add_child(mi)
	return mi
