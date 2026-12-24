extends RefCounted
class_name IsleSeasonalModelForge
## Dedicated 3D procedural sculptors for seasonal festival & specialty items
## (Bug-Off, Pumpkin Night, Winter Gift Eve, NYE, Spring Festival, Cherry Blossom,
## round specialty rugs & bespoke dishes) so every item unmistakably matches its name & purpose.
## Zero pure black (all colors enforced through M1 warm-ink luminance floor).


static var _seasonal_cache: Dictionary = {}
static var _merged_mat_cache: Dictionary = {}
const MAX_SEASONAL_CACHE := 128


static func clear_cache() -> void:
	_seasonal_cache.clear()
	_merged_mat_cache.clear()


static func _safe_col(c: Color) -> Color:
	var lum := 0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b
	if lum < 0.10:
		return Color(maxf(c.r, 0.16), maxf(c.g, 0.13), maxf(c.b, 0.13), c.a)
	return c


static func _box(parent: Node3D, pos: Vector3, sz: Vector3, col: Color, rot_deg: Vector3 = Vector3.ZERO, emissive_col: Color = Color(0, 0, 0, 0), emissive_e: float = 0.0, metallic: float = 0.0) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = sz
	mi.mesh = bm
	mi.position = pos
	mi.rotation_degrees = rot_deg
	var mat := StandardMaterial3D.new()
	mat.albedo_color = _safe_col(col)
	mat.roughness = 0.36 if metallic > 0.1 else 0.78
	mat.metallic = metallic
	if emissive_e > 0.01:
		mat.emission_enabled = true
		mat.emission = _safe_col(emissive_col if emissive_col.a > 0.01 else col)
		mat.emission_energy_multiplier = emissive_e
	mi.material_override = mat
	parent.add_child(mi)
	return mi


static func _cyl(parent: Node3D, pos: Vector3, r_top: float, r_bot: float, h: float, col: Color, rot_deg: Vector3 = Vector3.ZERO, segs: int = 10, metallic: float = 0.0, emissive_col: Color = Color(0, 0, 0, 0), emissive_e: float = 0.0) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = r_top
	cm.bottom_radius = r_bot
	cm.height = h
	cm.radial_segments = segs
	mi.mesh = cm
	mi.position = pos
	mi.rotation_degrees = rot_deg
	var mat := StandardMaterial3D.new()
	mat.albedo_color = _safe_col(col)
	mat.roughness = 0.38 if metallic > 0.1 else 0.80
	mat.metallic = metallic
	if emissive_e > 0.01:
		mat.emission_enabled = true
		mat.emission = _safe_col(emissive_col if emissive_col.a > 0.01 else col)
		mat.emission_energy_multiplier = emissive_e
	mi.material_override = mat
	parent.add_child(mi)
	return mi


static func _sph(parent: Node3D, pos: Vector3, r: float, sc: Vector3, col: Color, rot_deg: Vector3 = Vector3.ZERO, emissive_col: Color = Color(0, 0, 0, 0), emissive_e: float = 0.0, metallic: float = 0.0) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = r
	sm.height = r * 2.0
	sm.radial_segments = 10
	sm.rings = 6
	mi.mesh = sm
	mi.position = pos
	mi.scale = sc
	mi.rotation_degrees = rot_deg
	var mat := StandardMaterial3D.new()
	mat.albedo_color = _safe_col(col)
	mat.roughness = 0.36 if metallic > 0.1 else 0.76
	mat.metallic = metallic
	if emissive_e > 0.01:
		mat.emission_enabled = true
		mat.emission = _safe_col(emissive_col if emissive_col.a > 0.01 else col)
		mat.emission_energy_multiplier = emissive_e
	mi.material_override = mat
	parent.add_child(mi)
	return mi


static func _add_jack_o_lantern(parent: Node3D, center: Vector3, r: float, body_col: Color, glow: bool = true) -> void:
	# Ribbed pumpkin body (6 lobes) + stem + glowing carved eyes & smile on +Z
	for li in range(6):
		var a := float(li) * TAU / 6.0
		var lobe_c := body_col if (li % 2 == 0) else body_col.darkened(0.08)
		_sph(parent, center + Vector3(cos(a) * r * 0.24, 0.0, sin(a) * r * 0.24), r * 0.88, Vector3(0.95, 0.82, 0.95), lobe_c)
	# Curled green stem
	_cyl(parent, center + Vector3(0.0, r * 0.86, 0.0), r * 0.12, r * 0.18, r * 0.42, Color("#4D7E42"), Vector3(0.0, 0.0, 12.0), 8)
	# Carved glowing golden triangle eyes & smiling mouth on +Z front face
	var em_c := Color("#FFD858") if glow else Color("#463226")
	var em_e := 1.05 if glow else 0.0
	var fz := center.z + r * 0.92
	_box(parent, Vector3(center.x - r * 0.34, center.y + r * 0.18, fz), Vector3(r * 0.28, r * 0.24, r * 0.12), em_c, Vector3(0.0, 0.0, 45.0), em_c, em_e)
	_box(parent, Vector3(center.x + r * 0.34, center.y + r * 0.18, fz), Vector3(r * 0.28, r * 0.24, r * 0.12), em_c, Vector3(0.0, 0.0, 45.0), em_c, em_e)
	_box(parent, Vector3(center.x, center.y - r * 0.20, fz), Vector3(r * 0.72, r * 0.20, r * 0.12), em_c, Vector3.ZERO, em_c, em_e)


static func _get_shared_merged_material(is_em: bool, q_met: int, q_rough: int, em_col: Color, q_em_e: int) -> StandardMaterial3D:
	var em_hex := em_col.to_html(false) if is_em else ""
	var mkey := "%d|%d|%d|%s|%d" % [1 if is_em else 0, q_met, q_rough, em_hex, q_em_e]
	if _merged_mat_cache.has(mkey):
		return _merged_mat_cache[mkey] as StandardMaterial3D
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.metallic = float(q_met) * 0.1
	mat.roughness = float(q_rough) * 0.1
	if is_em:
		mat.emission_enabled = true
		mat.emission = em_col
		mat.emission_energy_multiplier = float(q_em_e) * 0.05
	_merged_mat_cache[mkey] = mat
	return mat


static func merge_static_primitives(root: Node3D, name_prefix: String = "MergedStatic", recursive_anonymous: bool = false) -> void:
	## PaletteMeshBatcher: merges direct opaque untextured StandardMaterial3D primitive MeshInstance3D
	## children into indexed ArrayMesh buckets keyed by quantized (is_emissive, metallic, roughness,
	## em_color, em_energy), preserving vertex-color albedos, PBR metallic/roughness, and distinct
	## multi-color emissions while cutting 22-252 separate draw calls down to 1-4 indexed DCs.
	if root == null:
		return
	var buckets: Dictionary = {} # mkey -> {st, is_em, q_met, q_rough, em_col, q_em_e}
	var to_remove: Array[MeshInstance3D] = []
	var queue: Array[Dictionary] = []
	for ch in root.get_children():
		queue.append({"node": ch, "xf": Transform3D.IDENTITY})
	while not queue.is_empty():
		var item: Dictionary = queue.pop_front()
		var n := item["node"] as Node
		var parent_xf := item["xf"] as Transform3D
		if n is MeshInstance3D:
			var mi := n as MeshInstance3D
			if mi.mesh == null or mi.get_child_count() > 0:
				continue
			var smat := mi.material_override as StandardMaterial3D
			if smat == null:
				continue
			if smat.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED or smat.albedo_texture != null:
				continue
			if smat.shading_mode != BaseMaterial3D.SHADING_MODE_PER_PIXEL or smat.cull_mode != BaseMaterial3D.CULL_BACK:
				continue
			if mi.mesh.get_surface_count() != 1:
				continue
			var arrays := mi.mesh.surface_get_arrays(0)
			if arrays.is_empty():
				continue
			var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var norms: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
			if verts.is_empty() or norms.size() != verts.size():
				continue
			var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
			var is_em := smat.emission_enabled and smat.emission_energy_multiplier > 0.01
			var q_met := clampi(int(round(smat.metallic * 10.0)), 0, 10)
			var q_rough := clampi(int(round(smat.roughness * 10.0)), 0, 10)
			var em_col := _safe_col(smat.emission) if is_em else Color(0, 0, 0, 0)
			var q_em_e := clampi(int(round(smat.emission_energy_multiplier * 20.0)), 0, 100) if is_em else 0
			var mkey := "%d|%d|%d|%s|%d" % [1 if is_em else 0, q_met, q_rough, em_col.to_html(false) if is_em else "", q_em_e]
			if not buckets.has(mkey):
				var st_new := SurfaceTool.new()
				st_new.begin(Mesh.PRIMITIVE_TRIANGLES)
				buckets[mkey] = {
					"st": st_new,
					"is_em": is_em,
					"q_met": q_met,
					"q_rough": q_rough,
					"em_col": em_col,
					"q_em_e": q_em_e,
				}
			var st := buckets[mkey]["st"] as SurfaceTool
			var col := smat.albedo_color
			var xf := parent_xf * mi.transform
			var det := xf.basis.determinant()
			if absf(det) < 1e-8:
				continue
			var n_basis := xf.basis.inverse().transposed()
			var flip_wind := det < 0.0
			if indices.size() > 0:
				var ic := indices.size()
				var ti := 0
				while ti + 2 < ic:
					var i0 := indices[ti]
					var i1 := indices[ti + (2 if flip_wind else 1)]
					var i2 := indices[ti + (1 if flip_wind else 2)]
					st.set_color(col)
					st.set_normal((n_basis * norms[i0]).normalized())
					st.add_vertex(xf * verts[i0])
					st.set_color(col)
					st.set_normal((n_basis * norms[i1]).normalized())
					st.add_vertex(xf * verts[i1])
					st.set_color(col)
					st.set_normal((n_basis * norms[i2]).normalized())
					st.add_vertex(xf * verts[i2])
					ti += 3
			else:
				var vc := verts.size()
				var vi := 0
				while vi + 2 < vc:
					var v0 := vi
					var v1 := vi + (2 if flip_wind else 1)
					var v2 := vi + (1 if flip_wind else 2)
					st.set_color(col)
					st.set_normal((n_basis * norms[v0]).normalized())
					st.add_vertex(xf * verts[v0])
					st.set_color(col)
					st.set_normal((n_basis * norms[v1]).normalized())
					st.add_vertex(xf * verts[v1])
					st.set_color(col)
					st.set_normal((n_basis * norms[v2]).normalized())
					st.add_vertex(xf * verts[v2])
					vi += 3
			to_remove.append(mi)
		elif recursive_anonymous and n is Node3D:
			var n3 := n as Node3D
			# Never collapse across named interactive/animated pivot nodes or rigs
			if n3.name in ["HearthFlame", "BodyPivot", "HeadCrownPivot", "LeftArmPivot", "RightArmPivot", "MannequinRig", "AccessoryRig"]:
				continue
			var sub_xf := parent_xf * n3.transform
			for gch in n3.get_children():
				queue.append({"node": gch, "xf": sub_xf})
	if to_remove.is_empty():
		return
	for mi_old in to_remove:
		var p_old := mi_old.get_parent()
		if p_old != null:
			p_old.remove_child(mi_old)
		mi_old.free()
	var b_idx := 0
	for mkey_k in buckets.keys():
		var b: Dictionary = buckets[mkey_k] as Dictionary
		var st_b := b["st"] as SurfaceTool
		st_b.index()
		var am := st_b.commit()
		if am == null:
			continue
		var mi_out := MeshInstance3D.new()
		mi_out.name = "%s_%d" % [name_prefix, b_idx]
		mi_out.mesh = am
		mi_out.material_override = _get_shared_merged_material(
			bool(b["is_em"]),
			int(b["q_met"]),
			int(b["q_rough"]),
			b["em_col"] as Color,
			int(b["q_em_e"])
		)
		root.add_child(mi_out)
		b_idx += 1


static func _merge_seasonal_primitives(root: Node3D) -> void:
	merge_static_primitives(root, "MergedSeasonal", false)


static func _instantiate_cached_seasonal(root: Node3D, entry: Dictionary) -> void:
	var parts: Array = entry.get("parts", []) as Array
	for pv in parts:
		var pd := pv as Dictionary
		var mi := MeshInstance3D.new()
		mi.name = String(pd.get("name", "SeasonalPart"))
		mi.mesh = pd.get("mesh", null) as Mesh
		mi.material_override = pd.get("mat", null) as Material
		mi.transform = pd.get("xf", Transform3D.IDENTITY) as Transform3D
		root.add_child(mi)
	if bool(entry.get("emissive_glow", false)):
		root.set_meta("emissive_glow", true)


static func try_build_item(root: Node3D, item_id: String) -> bool:
	if _seasonal_cache.has(item_id):
		_instantiate_cached_seasonal(root, _seasonal_cache[item_id] as Dictionary)
		return true
	var tmp := Node3D.new()
	if not _build_seasonal_raw(tmp, item_id):
		tmp.free()
		return false
	_merge_seasonal_primitives(tmp)
	var parts: Array[Dictionary] = []
	for ch in tmp.get_children():
		var mi := ch as MeshInstance3D
		if mi != null and mi.mesh != null:
			parts.append({
				"name": String(mi.name),
				"mesh": mi.mesh,
				"mat": mi.material_override,
				"xf": mi.transform,
			})
	var entry := {
		"parts": parts,
		"emissive_glow": tmp.has_meta("emissive_glow"),
	}
	tmp.free()
	if _seasonal_cache.size() >= MAX_SEASONAL_CACHE:
		_seasonal_cache.erase(_seasonal_cache.keys()[0])
	_seasonal_cache[item_id] = entry
	_instantiate_cached_seasonal(root, entry)
	return true


static func _build_seasonal_raw(root: Node3D, item_id: String) -> bool:
	match item_id:
		# ======================================================================
		# 1. BUG-OFF (盛夏捕虫大会)
		# ======================================================================
		"furn_artisanal_bug_cage":
			# Handcrafted slatted golden-bamboo bug cage with handle, leafy branch & glowing firefly inside!
			_box(root, Vector3(0.0, 0.04, 0.0), Vector3(0.58, 0.08, 0.42), Color("#7C5032"))
			_box(root, Vector3(0.0, 0.48, 0.0), Vector3(0.58, 0.07, 0.42), Color("#B88446"))
			# Four sturdy bamboo corner posts
			for sx in [-0.25, 0.25]:
				for sz in [-0.17, 0.17]:
					_cyl(root, Vector3(sx, 0.26, sz), 0.032, 0.034, 0.42, Color("#D6A65A"), Vector3.ZERO, 8)
			# Vertical bamboo cage slats along front, back & sides
			for bx in [-0.15, -0.05, 0.05, 0.15]:
				_cyl(root, Vector3(bx, 0.26, 0.18), 0.014, 0.014, 0.38, Color("#E4BC74"), Vector3.ZERO, 6)
				_cyl(root, Vector3(bx, 0.26, -0.18), 0.014, 0.014, 0.38, Color("#C69450"), Vector3.ZERO, 6)
			for bz in [-0.08, 0.0, 0.08]:
				_cyl(root, Vector3(-0.26, 0.26, bz), 0.014, 0.014, 0.38, Color("#D8AA60"), Vector3.ZERO, 6)
				_cyl(root, Vector3(0.26, 0.26, bz), 0.014, 0.014, 0.38, Color("#D8AA60"), Vector3.ZERO, 6)
			# Arched brass/bamboo carrying handle on top
			_cyl(root, Vector3(-0.14, 0.56, 0.0), 0.022, 0.022, 0.16, Color("#966838"), Vector3(0.0, 0.0, -24.0), 8)
			_cyl(root, Vector3(0.14, 0.56, 0.0), 0.022, 0.022, 0.16, Color("#966838"), Vector3(0.0, 0.0, 24.0), 8)
			_cyl(root, Vector3(0.0, 0.62, 0.0), 0.024, 0.024, 0.28, Color("#DFB454"), Vector3(0.0, 0.0, 90.0), 8, 0.48)
			# Inside cage: mossy green twig + leaf + cute glowing golden-green beetle/firefly!
			_cyl(root, Vector3(0.0, 0.18, 0.0), 0.025, 0.032, 0.34, Color("#6C4A30"), Vector3(0.0, 0.0, 56.0), 6)
			_sph(root, Vector3(-0.10, 0.22, 0.02), 0.08, Vector3(1.3, 0.45, 0.9), Color("#5DA650"), Vector3(0.0, 18.0, 16.0))
			_sph(root, Vector3(0.08, 0.26, 0.02), 0.068, Vector3(1.15, 0.85, 0.9), Color("#F6DA5E"), Vector3.ZERO, Color("#FFE878"), 0.85)
			root.set_meta("emissive_glow", true)
			return true

		"furn_termite_mound":
			# Sculpted warm terracotta-ochre meadow termite mound with clustered organic spires, dark tunnels & dry grass!
			_cyl(root, Vector3(0.0, 0.05, 0.0), 0.44, 0.48, 0.10, Color("#9C6440"), Vector3.ZERO, 12)
			# Central tall tapered clay spire
			_cyl(root, Vector3(0.0, 0.42, 0.0), 0.10, 0.30, 0.72, Color("#C67C4E"), Vector3(0.0, 0.0, 3.0), 10)
			_sph(root, Vector3(-0.02, 0.78, 0.0), 0.10, Vector3(1.0, 1.25, 1.0), Color("#D88E5E"))
			# Flanking organic clay chimneys
			_cyl(root, Vector3(-0.22, 0.28, 0.10), 0.075, 0.18, 0.46, Color("#B46B42"), Vector3(6.0, 0.0, 10.0), 10)
			_sph(root, Vector3(-0.26, 0.51, 0.12), 0.075, Vector3(1.0, 1.15, 1.0), Color("#CC8052"))
			_cyl(root, Vector3(0.22, 0.32, 0.06), 0.085, 0.19, 0.54, Color("#BA7246"), Vector3(-5.0, 0.0, -9.0), 10)
			_sph(root, Vector3(0.26, 0.58, 0.04), 0.085, Vector3(1.0, 1.15, 1.0), Color("#D48A5A"))
			_cyl(root, Vector3(0.04, 0.24, -0.18), 0.075, 0.17, 0.40, Color("#A8623C"), Vector3(-8.0, 0.0, 0.0), 8)
			# Dark ventilation tunnel openings on +Z face
			_sph(root, Vector3(0.0, 0.34, 0.21), 0.068, Vector3(0.85, 1.25, 0.55), Color("#463028"))
			_sph(root, Vector3(-0.18, 0.22, 0.22), 0.048, Vector3(0.9, 1.1, 0.55), Color("#463028"))
			_sph(root, Vector3(0.18, 0.38, 0.17), 0.045, Vector3(0.9, 1.1, 0.55), Color("#463028"))
			# Dry meadow grass tufts around base
			for gx in [-0.34, 0.34, 0.08]:
				_box(root, Vector3(gx, 0.12, 0.26 if gx > -0.1 else 0.18), Vector3(0.06, 0.16, 0.04), Color("#88A84C"), Vector3(0.0, 0.0, -18.0 if gx < 0.0 else 18.0))
			return true

		"furn_spider_doorplate":
			# Rustic circular twig wreath woven with crisp silver-ivory spiderweb & cute dark spider!
			var cy := 0.36
			var ring_r := 0.28
			# Hanging brass peg & hemp loop at top
			_cyl(root, Vector3(0.0, 0.72, 0.02), 0.036, 0.036, 0.045, Color("#EAC465"), Vector3(90.0, 0.0, 0.0), 10, 0.50)
			_cyl(root, Vector3(-0.04, 0.67, 0.02), 0.014, 0.014, 0.11, Color("#DFC492"), Vector3(0.0, 0.0, -24.0), 6)
			_cyl(root, Vector3(0.04, 0.67, 0.02), 0.014, 0.014, 0.11, Color("#DFC492"), Vector3(0.0, 0.0, 24.0), 6)
			# Circular rustic brown twig ring (12 segments)
			for wi in range(12):
				var a := float(wi) * TAU / 12.0
				var tc := Color("#7E5436") if (wi % 2 == 0) else Color("#986844")
				_box(root, Vector3(cos(a) * ring_r, cy + sin(a) * ring_r, 0.02), Vector3(0.17, 0.055, 0.055), tc, Vector3(0.0, 0.0, rad_to_deg(a) + 90.0))
			# Crisp ivory-silver spiderweb spokes & concentric rings spanning the hollow interior
			for si in range(4):
				_box(root, Vector3(0.0, cy, 0.025), Vector3(0.52, 0.020, 0.016), Color("#F0EAE0"), Vector3(0.0, 0.0, float(si) * 45.0))
			for ri in range(8):
				var ra := float(ri) * TAU / 8.0
				_box(root, Vector3(cos(ra) * 0.15, cy + sin(ra) * 0.15, 0.028), Vector3(0.13, 0.018, 0.016), Color("#E6DFD2"), Vector3(0.0, 0.0, rad_to_deg(ra) + 90.0))
			# Cute stylized charcoal-plum spider perched near center-left
			var sp_c := Vector3(-0.05, cy - 0.02, 0.055)
			_sph(root, sp_c, 0.072, Vector3(1.0, 1.15, 0.72), Color("#3E364C"))
			_sph(root, sp_c + Vector3(0.0, -0.075, 0.01), 0.048, Vector3(1.0, 0.9, 0.7), Color("#4E445E"))
			for ls in [-1.0, 1.0]:
				for ly in [-0.04, 0.0, 0.04, 0.08]:
					_box(root, sp_c + Vector3(ls * 0.10, ly - 0.02, -0.005), Vector3(0.10, 0.020, 0.018), Color("#3E364C"), Vector3(0.0, 0.0, ls * (ly * 280.0)))
			# Cute bright cream eyes on spider
			for ex in [-0.018, 0.018]:
				_sph(root, sp_c + Vector3(ex, -0.08, 0.042), 0.014, Vector3.ONE, Color("#FAF4E6"))
			return true

		"furn_butterfly_wall_art":
			# Dark walnut specimen display frame showcasing a vibrant turquoise-azure & gold swallowtail butterfly!
			_box(root, Vector3(0.0, 0.38, 0.0), Vector3(0.76, 0.62, 0.06), Color("#6E462C"))
			_box(root, Vector3(0.0, 0.38, 0.026), Vector3(0.64, 0.50, 0.028), Color("#F6EFE0"))
			# Subtle cream inner museum mount border
			_box(root, Vector3(0.0, 0.38, 0.036), Vector3(0.56, 0.42, 0.012), Color("#EFE6D2"))
			# Bold sculpted turquoise-blue & golden swallowtail butterfly (+Z front face)
			var bcy := 0.39
			# Upper wings
			for side in [-1.0, 1.0]:
				_sph(root, Vector3(side * 0.145, bcy + 0.065, 0.054), 0.13, Vector3(1.20, 0.88, 0.18), Color("#2C3E58"), Vector3(0.0, 0.0, side * 18.0))
				_sph(root, Vector3(side * 0.135, bcy + 0.065, 0.064), 0.102, Vector3(1.16, 0.82, 0.14), Color("#42B2DA"), Vector3(0.0, 0.0, side * 18.0))
				# Lower wings + swallowtail tips
				_sph(root, Vector3(side * 0.105, bcy - 0.075, 0.054), 0.095, Vector3(0.95, 1.05, 0.18), Color("#2C3E58"), Vector3(0.0, 0.0, -side * 12.0))
				_sph(root, Vector3(side * 0.100, bcy - 0.070, 0.064), 0.074, Vector3(0.92, 0.98, 0.14), Color("#64D0E8"), Vector3(0.0, 0.0, -side * 12.0))
				# Golden wing spots
				_sph(root, Vector3(side * 0.16, bcy + 0.08, 0.074), 0.034, Vector3(1.0, 1.0, 0.3), Color("#F6CC54"))
				_sph(root, Vector3(side * 0.11, bcy - 0.09, 0.074), 0.026, Vector3(1.0, 1.0, 0.3), Color("#F08A5D"))
			# Butterfly thorax & antennae
			_cyl(root, Vector3(0.0, bcy, 0.068), 0.024, 0.020, 0.24, Color("#342E38"), Vector3.ZERO, 8)
			_cyl(root, Vector3(-0.04, bcy + 0.15, 0.068), 0.008, 0.008, 0.10, Color("#342E38"), Vector3(0.0, 0.0, 26.0), 6)
			_cyl(root, Vector3(0.04, bcy + 0.15, 0.068), 0.008, 0.008, 0.10, Color("#342E38"), Vector3(0.0, 0.0, -26.0), 6)
			return true

		"furn_toy_centipede":
			# Curved S-shaped hand-carved glossy redwood wooden centipede figurine on a warm-oak coaster base!
			_cyl(root, Vector3(0.0, 0.028, 0.0), 0.36, 0.38, 0.055, Color("#D2AA76"), Vector3.ZERO, 14)
			var seg_pts: Array[Vector3] = [
				Vector3(-0.24, 0.095, -0.06),
				Vector3(-0.16, 0.105,  0.02),
				Vector3(-0.06, 0.110,  0.08),
				Vector3( 0.05, 0.110,  0.06),
				Vector3( 0.14, 0.105, -0.02),
				Vector3( 0.22, 0.098, -0.08),
				Vector3( 0.28, 0.092, -0.02),
			]
			for si in range(seg_pts.size()):
				var sp := seg_pts[si]
				var sc_c := Color("#A84A34") if (si % 2 == 0) else Color("#CA6844")
				var r_s := 0.072 if si == 0 else (0.066 if si < seg_pts.size() - 1 else 0.052)
				_sph(root, sp, r_s, Vector3(1.15, 0.78, 1.05), sc_c)
				# Little golden carved wooden legs on both flanks
				_box(root, sp + Vector3(0.0, -0.02, 0.09), Vector3(0.025, 0.022, 0.085), Color("#E6B856"), Vector3(18.0, 0.0, 0.0))
				_box(root, sp + Vector3(0.0, -0.02, -0.09), Vector3(0.025, 0.022, 0.085), Color("#E6B856"), Vector3(-18.0, 0.0, 0.0))
			# Curved golden wooden antennae & cute bright eyes on head
			_cyl(root, Vector3(-0.32, 0.13, -0.10), 0.010, 0.012, 0.12, Color("#F2C44E"), Vector3(18.0, 0.0, 56.0), 6)
			_cyl(root, Vector3(-0.32, 0.13, -0.02), 0.010, 0.012, 0.12, Color("#F2C44E"), Vector3(-18.0, 0.0, 56.0), 6)
			_sph(root, Vector3(-0.28, 0.12, -0.02), 0.018, Vector3.ONE, Color("#FAF4E6"))
			_sph(root, Vector3(-0.28, 0.12, -0.10), 0.018, Vector3.ONE, Color("#FAF4E6"))
			return true

		"furn_toy_cockroach":
			# Cute hand-carved glossy wooden rhinoceros/stag beetle figurine ("手作甲壳小摆件") on an oak plinth!
			_cyl(root, Vector3(0.0, 0.03, 0.0), 0.30, 0.32, 0.06, Color("#C99A64"), Vector3.ZERO, 14)
			# Glossy domed mahogany carapace shell + pronotum collar
			_sph(root, Vector3(-0.04, 0.155, 0.0), 0.155, Vector3(1.32, 0.78, 0.98), Color("#7A4430"))
			_sph(root, Vector3(-0.04, 0.19, 0.0), 0.125, Vector3(1.18, 0.45, 0.80), Color("#A46244"))
			_box(root, Vector3(-0.05, 0.21, 0.0), Vector3(0.32, 0.022, 0.020), Color("#4E2C20"))
			# Beetle head + iconic curved rhinoceros/stag horn!
			_sph(root, Vector3(0.15, 0.13, 0.0), 0.095, Vector3(0.95, 0.80, 0.95), Color("#5E3426"))
			_cyl(root, Vector3(0.24, 0.19, 0.0), 0.018, 0.034, 0.18, Color("#4E2B20"), Vector3(0.0, 0.0, -34.0), 8)
			_box(root, Vector3(0.28, 0.26, 0.0), Vector3(0.075, 0.028, 0.065), Color("#5E3426"), Vector3(0.0, 0.0, 24.0))
			# Six carved dark-wood legs & cute cream eyes
			for lx in [-0.14, 0.0, 0.12]:
				for zs in [-1.0, 1.0]:
					_box(root, Vector3(lx, 0.09, zs * 0.17), Vector3(0.030, 0.028, 0.11), Color("#5A3426"), Vector3(zs * 28.0, 0.0, 0.0))
			for ez in [-0.06, 0.06]:
				_sph(root, Vector3(0.19, 0.15, ez), 0.020, Vector3.ONE, Color("#FAF4E6"))
			return true

		"furn_ladybug_umbrella_stand":
			# Glossy crimson polka-dot ceramic ladybug umbrella stand holding two folded umbrellas with curved wooden J-handles!
			# Base & crimson ceramic jar body
			_cyl(root, Vector3(0.0, 0.04, 0.0), 0.24, 0.26, 0.08, Color("#3E363E"), Vector3.ZERO, 14)
			_cyl(root, Vector3(0.0, 0.30, 0.0), 0.25, 0.22, 0.46, Color("#DC4844"), Vector3.ZERO, 16)
			_cyl(root, Vector3(0.0, 0.54, 0.0), 0.265, 0.255, 0.06, Color("#38323A"), Vector3.ZERO, 16)
			_cyl(root, Vector3(0.0, 0.555, 0.0), 0.20, 0.20, 0.04, Color("#4E4246"), Vector3.ZERO, 14)
			# Bold charcoal ladybug polka dots around the crimson ceramic jar
			for di in range(6):
				var da := float(di) * TAU / 6.0 + 0.2
				var dy := 0.24 if (di % 2 == 0) else 0.38
				_sph(root, Vector3(cos(da) * 0.23, dy, sin(da) * 0.23), 0.062, Vector3(1.0, 1.0, 1.0), Color("#342E38"))
			# Two folded colorful umbrellas protruding from inside the stand + iconic curved oak J-handles!
			# 1) Sunny yellow folded umbrella
			_cyl(root, Vector3(-0.07, 0.64, 0.04), 0.046, 0.062, 0.42, Color("#F4C84A"), Vector3(6.0, 0.0, 10.0), 10)
			_cyl(root, Vector3(-0.11, 0.88, 0.06), 0.018, 0.018, 0.14, Color("#966238"), Vector3(6.0, 0.0, 10.0), 8)
			_box(root, Vector3(-0.16, 0.94, 0.07), Vector3(0.11, 0.032, 0.032), Color("#966238"), Vector3(0.0, 0.0, 12.0))
			_box(root, Vector3(-0.20, 0.90, 0.07), Vector3(0.032, 0.08, 0.032), Color("#966238"))
			# 2) Sky-mint folded umbrella
			_cyl(root, Vector3(0.08, 0.62, -0.04), 0.044, 0.058, 0.40, Color("#56BEBA"), Vector3(-6.0, 0.0, -12.0), 10)
			_cyl(root, Vector3(0.12, 0.85, -0.06), 0.018, 0.018, 0.14, Color("#865432"), Vector3(-6.0, 0.0, -12.0), 8)
			_box(root, Vector3(0.17, 0.91, -0.07), Vector3(0.11, 0.032, 0.032), Color("#865432"), Vector3(0.0, 0.0, -12.0))
			_box(root, Vector3(0.21, 0.87, -0.07), Vector3(0.032, 0.08, 0.032), Color("#865432"))
			return true

		"rug_ladybug_meadow":
			# Genuine CIRCULAR meadow-green woven rug with cute crimson polka-dot ladybug in the center!
			_cyl(root, Vector3(0.0, 0.018, 0.0), 1.04, 1.06, 0.036, Color("#4E8E46"), Vector3.ZERO, 20)
			_cyl(root, Vector3(0.0, 0.025, 0.0), 0.90, 0.90, 0.038, Color("#82C264"), Vector3.ZERO, 20)
			# Small white clover blossoms around meadow border
			for fi in range(6):
				var fa := float(fi) * TAU / 6.0 + 0.4
				_cyl(root, Vector3(cos(fa) * 0.72, 0.048, sin(fa) * 0.72), 0.08, 0.08, 0.018, Color("#FAF4E6"), Vector3.ZERO, 8)
			# Bold crimson ladybug centerpiece with crisp raised charcoal seam & polka dots!
			_sph(root, Vector3(0.0, 0.056, 0.06), 0.44, Vector3(1.05, 0.13, 1.08), Color("#DC4642"))
			_box(root, Vector3(0.0, 0.098, 0.08), Vector3(0.08, 0.042, 0.84), Color("#322C36"))
			_sph(root, Vector3(0.0, 0.064, -0.40), 0.23, Vector3(1.12, 0.16, 0.86), Color("#322C36"))
			for ex in [-0.09, 0.09]:
				_cyl(root, Vector3(ex, 0.098, -0.47), 0.050, 0.050, 0.03, Color("#FAF4E6"), Vector3.ZERO, 8)
			for dp in [Vector3(-0.20, 0.098, -0.06), Vector3(0.20, 0.098, -0.06), Vector3(-0.22, 0.098, 0.22), Vector3(0.22, 0.098, 0.22)]:
				_cyl(root, dp, 0.102, 0.102, 0.040, Color("#322C36"), Vector3.ZERO, 10)
			return true

		# ======================================================================
		# 2. PUMPKIN NIGHT (秋夜南瓜节)
		# ======================================================================
		"furn_spooky_lantern_set":
			# Glowing trio of carved autumn jack-o'-lanterns on a rustic hay & maple-leaf base!
			_cyl(root, Vector3(0.0, 0.04, 0.0), 0.44, 0.48, 0.08, Color("#8A5E3A"), Vector3.ZERO, 12)
			_cyl(root, Vector3(0.0, 0.06, 0.0), 0.38, 0.40, 0.05, Color("#C67C3E"), Vector3.ZERO, 12)
			_add_jack_o_lantern(root, Vector3(0.0, 0.27, -0.02), 0.22, Color("#EC7C2C"), true)
			_add_jack_o_lantern(root, Vector3(-0.26, 0.19, 0.14), 0.135, Color("#F2A838"), true)
			_add_jack_o_lantern(root, Vector3(0.26, 0.18, 0.12), 0.125, Color("#F0E2C6"), true)
			root.set_meta("emissive_glow", true)
			return true

		"furn_spooky_arch":
			# Festive autumn vine & 5-pumpkin celebration archway!
			for sx in [-0.74, 0.74]:
				_cyl(root, Vector3(sx, 0.66, 0.0), 0.13, 0.16, 1.32, Color("#5E3E2E"), Vector3.ZERO, 10)
				_box(root, Vector3(sx, 0.09, 0.0), Vector3(0.38, 0.18, 0.36), Color("#8E867E"))
				_sph(root, Vector3(sx * 0.90, 0.56, 0.12), 0.12, Vector3(1.1, 1.3, 0.8), Color("#568C48"))
				_add_jack_o_lantern(root, Vector3(sx, 0.30, 0.10), 0.18, Color("#EC7C2C"), true)
			# Curved arch span built from angled warm-wood + vine segments
			_box(root, Vector3(-0.48, 1.38, 0.0), Vector3(0.56, 0.18, 0.22), Color("#6E4832"), Vector3(0.0, 0.0, 32.0))
			_box(root, Vector3( 0.48, 1.38, 0.0), Vector3(0.56, 0.18, 0.22), Color("#6E4832"), Vector3(0.0, 0.0, -32.0))
			_box(root, Vector3(0.0, 1.54, 0.0), Vector3(0.66, 0.20, 0.24), Color("#6E4832"))
			# Three glowing carved pumpkins crowning the curved arch!
			_add_jack_o_lantern(root, Vector3(-0.44, 1.48, 0.05), 0.17, Color("#F2A236"), true)
			_add_jack_o_lantern(root, Vector3( 0.44, 1.48, 0.05), 0.17, Color("#F2A236"), true)
			_add_jack_o_lantern(root, Vector3(0.0, 1.72, 0.04), 0.23, Color("#EE7828"), true)
			root.set_meta("emissive_glow", true)
			return true

		"furn_spooky_tower":
			# Unmistakable 3-tier stacked carved jack-o'-lantern pumpkin tower topped with a purple witch hat!
			_cyl(root, Vector3(0.0, 0.06, 0.0), 0.36, 0.40, 0.12, Color("#96908A"), Vector3.ZERO, 12)
			_add_jack_o_lantern(root, Vector3(0.0, 0.32, 0.0), 0.25, Color("#E87428"), true)
			_add_jack_o_lantern(root, Vector3(0.0, 0.70, 0.0), 0.20, Color("#F2A034"), true)
			_add_jack_o_lantern(root, Vector3(0.0, 1.02, 0.0), 0.155, Color("#EC7E2E"), true)
			# Jaunty pointed purple witch hat crowning the top pumpkin!
			_cyl(root, Vector3(0.0, 1.18, 0.0), 0.24, 0.24, 0.035, Color("#563E7A"), Vector3(0.0, 0.0, 6.0), 12)
			_cyl(root, Vector3(0.0, 1.24, 0.0), 0.135, 0.145, 0.06, Color("#F2C44E"), Vector3(0.0, 0.0, 6.0), 12)
			_cyl(root, Vector3(-0.02, 1.38, 0.0), 0.015, 0.13, 0.26, Color("#563E7A"), Vector3(0.0, 0.0, 14.0), 10)
			root.set_meta("emissive_glow", true)
			return true

		"furn_spooky_scarecrow":
			# Unmistakable Pumpkin-Head Scarecrow on wooden stake with outstretched straw arms & pointed witch hat!
			_cyl(root, Vector3(0.0, 0.04, 0.0), 0.28, 0.32, 0.08, Color("#8E7250"), Vector3.ZERO, 10)
			# Vertical stake & horizontal crossbar arms
			_cyl(root, Vector3(0.0, 0.56, 0.0), 0.048, 0.055, 1.08, Color("#7A4E30"), Vector3.ZERO, 8)
			_cyl(root, Vector3(0.0, 0.78, 0.0), 0.036, 0.036, 1.04, Color("#7A4E30"), Vector3(0.0, 0.0, 90.0), 8)
			# Autumn burlap scarecrow tunic + dark patch + rope belt
			_cyl(root, Vector3(0.0, 0.62, 0.0), 0.15, 0.22, 0.44, Color("#C67C42"), Vector3.ZERO, 10)
			_box(root, Vector3(0.08, 0.58, 0.17), Vector3(0.12, 0.12, 0.03), Color("#7A4E6E"))
			_cyl(root, Vector3(0.0, 0.54, 0.0), 0.20, 0.20, 0.045, Color("#E8C466"), Vector3.ZERO, 10)
			# Outstretched sleeves + bright golden straw tufts poking out of sleeves & hem!
			_box(root, Vector3(0.0, 0.78, 0.0), Vector3(0.76, 0.14, 0.14), Color("#B46B38"))
			for sx in [-0.46, 0.46]:
				_cyl(root, Vector3(sx, 0.78, 0.0), 0.075, 0.04, 0.22, Color("#F2CC64"), Vector3(0.0, 0.0, 90.0 if sx < 0.0 else -90.0), 8)
			_cyl(root, Vector3(0.0, 0.37, 0.0), 0.24, 0.19, 0.12, Color("#F2CC64"), Vector3.ZERO, 10)
			# Carved glowing jack-o'-lantern head + purple witch hat!
			_add_jack_o_lantern(root, Vector3(0.0, 1.04, 0.0), 0.20, Color("#EC7E2E"), true)
			_cyl(root, Vector3(0.0, 1.24, 0.0), 0.30, 0.30, 0.04, Color("#563E7A"), Vector3(0.0, 0.0, -8.0), 12)
			_cyl(root, Vector3(0.0, 1.30, 0.0), 0.16, 0.17, 0.06, Color("#F2C44E"), Vector3(0.0, 0.0, -8.0), 12)
			_cyl(root, Vector3(0.03, 1.46, 0.0), 0.018, 0.155, 0.28, Color("#563E7A"), Vector3(0.0, 0.0, -16.0), 10)
			root.set_meta("emissive_glow", true)
			return true

		"furn_spooky_table":
			# Round autumn pumpkin banquet table (height ~1.30m matching indoor table host!) with scalloped orange cloth & mini pumpkin!
			_cyl(root, Vector3(0.0, 0.08, 0.0), 0.48, 0.56, 0.16, Color("#5C3A28"), Vector3.ZERO, 14)
			_cyl(root, Vector3(0.0, 0.62, 0.0), 0.18, 0.24, 0.96, Color("#6C442E"), Vector3.ZERO, 12)
			# Wide round tabletop + warm pumpkin-orange draped tablecloth & purple runner
			_cyl(root, Vector3(0.0, 1.18, 0.0), 0.98, 0.96, 0.14, Color("#6C442E"), Vector3.ZERO, 18)
			_cyl(root, Vector3(0.0, 1.26, 0.0), 1.02, 1.04, 0.12, Color("#EC8234"), Vector3.ZERO, 18)
			_cyl(root, Vector3(0.0, 1.16, 0.0), 1.05, 1.08, 0.12, Color("#D86E28"), Vector3.ZERO, 18)
			_box(root, Vector3(0.0, 1.33, 0.0), Vector3(1.88, 0.03, 0.46), Color("#6C4A88"))
			_box(root, Vector3(0.0, 1.335, 0.0), Vector3(1.88, 0.025, 0.08), Color("#F2C44E"))
			# Cute carved glowing mini pumpkin centerpiece on table
			_add_jack_o_lantern(root, Vector3(0.0, 1.48, 0.0), 0.17, Color("#F29636"), true)
			root.set_meta("emissive_glow", true)
			return true

		"furn_spooky_candy_set":
			# Two-tier dark-iron autumn Halloween candy & pumpkin treat stand!
			_cyl(root, Vector3(0.0, 0.04, 0.0), 0.14, 0.18, 0.06, Color("#483C4E"), Vector3.ZERO, 12)
			_cyl(root, Vector3(0.0, 0.24, 0.0), 0.032, 0.038, 0.38, Color("#483C4E"), Vector3.ZERO, 10)
			# Lower tier platter with colorful wrapped candies & pumpkin treats
			_cyl(root, Vector3(0.0, 0.16, 0.0), 0.30, 0.26, 0.04, Color("#5E446E"), Vector3.ZERO, 14)
			_cyl(root, Vector3(0.0, 0.18, 0.0), 0.28, 0.28, 0.02, Color("#F2C44E"), Vector3.ZERO, 14)
			var candy_cols := [Color("#EC7E2E"), Color("#D84E5A"), Color("#8658A8"), Color("#68BE7A"), Color("#F6CC52")]
			for ci in range(5):
				var ca := float(ci) * TAU / 5.0
				_sph(root, Vector3(cos(ca) * 0.17, 0.23, sin(ca) * 0.17), 0.058, Vector3(1.25, 0.78, 0.85), candy_cols[ci], Vector3(0.0, rad_to_deg(-ca), 0.0))
			# Upper tier platter + smiling mini pumpkin candy bowl + amber lollipop!
			_cyl(root, Vector3(0.0, 0.38, 0.0), 0.20, 0.17, 0.038, Color("#5E446E"), Vector3.ZERO, 14)
			_add_jack_o_lantern(root, Vector3(-0.04, 0.48, 0.02), 0.105, Color("#EE8230"), true)
			_cyl(root, Vector3(0.11, 0.47, -0.02), 0.014, 0.014, 0.16, Color("#FAF4E6"), Vector3(0.0, 0.0, -18.0), 6)
			_cyl(root, Vector3(0.14, 0.56, -0.02), 0.068, 0.068, 0.034, Color("#F6C84C"), Vector3(90.0, 0.0, -18.0), 10)
			root.set_meta("emissive_glow", true)
			return true

		"furn_spooky_carriage":
			# Iconic Starry Pumpkin Coach Carriage with giant ribbed pumpkin cab, glowing arched window, golden crown & 4 spoked wheels!
			# Curved dark-plum & gold carriage frame chassis
			_box(root, Vector3(0.0, 0.26, 0.0), Vector3(1.12, 0.10, 0.62), Color("#4A3854"))
			_box(root, Vector3(0.0, 0.30, 0.0), Vector3(1.16, 0.04, 0.66), Color("#F2C44E"), Vector3.ZERO, Color(0, 0, 0, 0), 0.0, 0.55)
			# Giant sculpted ribbed orange pumpkin coach cabin
			for li in range(8):
				var la := float(li) * TAU / 8.0
				var lc := Color("#EE8430") if (li % 2 == 0) else Color("#DC7024")
				_sph(root, Vector3(cos(la) * 0.15, 0.66, sin(la) * 0.15), 0.42, Vector3(1.05, 0.92, 0.96), lc)
			# Glowing golden arched coach windows on front/back (+Z / -Z)
			for wz in [-0.46, 0.46]:
				_box(root, Vector3(0.0, 0.68, wz), Vector3(0.32, 0.30, 0.06), Color("#F2C44E"), Vector3.ZERO, Color(0, 0, 0, 0), 0.0, 0.55)
				_box(root, Vector3(0.0, 0.68, wz * 1.04), Vector3(0.24, 0.22, 0.05), Color("#FFE278"), Vector3.ZERO, Color("#FFD860"), 1.0)
			# Royal golden crown & curled vine finial on roof
			_cyl(root, Vector3(0.0, 1.07, 0.0), 0.18, 0.14, 0.12, Color("#F4C84E"), Vector3.ZERO, 10, 0.58)
			_cyl(root, Vector3(0.0, 1.18, 0.0), 0.045, 0.065, 0.14, Color("#4E8446"), Vector3(0.0, 0.0, 18.0), 8)
			# Driver's perch & curved shafts at +X front
			_box(root, Vector3(0.62, 0.42, 0.0), Vector3(0.20, 0.22, 0.44), Color("#5A3E68"))
			# Four bold spoked golden-rim carriage wheels (large rear -X, front +X)
			var wspecs: Array = [[-0.42, 0.30, 0.28], [0.46, 0.24, 0.22]]
			for ws in wspecs:
				var wx := float(ws[0]); var wy := float(ws[1]); var wr := float(ws[2])
				for zs in [-0.38, 0.38]:
					_cyl(root, Vector3(wx, wy, zs), wr, wr, 0.06, Color("#F2C44E"), Vector3(90.0, 0.0, 0.0), 14, 0.55)
					_cyl(root, Vector3(wx, wy, zs * 1.02), wr * 0.72, wr * 0.72, 0.068, Color("#483852"), Vector3(90.0, 0.0, 0.0), 12)
					_cyl(root, Vector3(wx, wy, zs * 1.05), wr * 0.24, wr * 0.24, 0.08, Color("#F6D466"), Vector3(90.0, 0.0, 0.0), 8, 0.58)
					_box(root, Vector3(wx, wy, zs * 1.03), Vector3(wr * 1.65, 0.035, 0.075), Color("#F2C44E"))
					_box(root, Vector3(wx, wy, zs * 1.03), Vector3(0.035, wr * 1.65, 0.075), Color("#F2C44E"))
			root.set_meta("emissive_glow", true)
			return true

		# ======================================================================
		# 3. WINTER GIFT EVE (冬夜赠礼节)
		# ======================================================================
		"furn_festive_wreath":
			# Lush evergreen pine winter wreath with pinecones, crimson holly berries, golden bells & red ribbon bow!
			var cy := 0.38
			var ring_r := 0.27
			for wi in range(16):
				var a := float(wi) * TAU / 16.0
				var pc := Color("#367246") if (wi % 2 == 0) else Color("#4C905A")
				_sph(root, Vector3(cos(a) * ring_r, cy + sin(a) * ring_r, 0.02), 0.095, Vector3(1.12, 1.05, 0.75), pc, Vector3(0.0, 0.0, rad_to_deg(a)))
			# Warm brown pinecones & bright crimson winter holly berries around ring
			for pi in range(4):
				var pa := float(pi) * TAU / 4.0 + 0.78
				_sph(root, Vector3(cos(pa) * ring_r, cy + sin(pa) * ring_r, 0.085), 0.056, Vector3(0.9, 1.25, 0.8), Color("#8A5838"), Vector3(0.0, 0.0, rad_to_deg(pa)))
			for bi in range(6):
				var ba := float(bi) * TAU / 6.0 + 0.25
				_sph(root, Vector3(cos(ba) * (ring_r + 0.02), cy + sin(ba) * (ring_r + 0.02), 0.095), 0.038, Vector3.ONE, Color("#DC4440"))
			# Twin gleaming golden jingle bells hanging inside the wreath!
			_cyl(root, Vector3(-0.055, cy - 0.08, 0.06), 0.032, 0.058, 0.11, Color("#F6CC52"), Vector3(0.0, 0.0, -14.0), 10, 0.58)
			_cyl(root, Vector3( 0.055, cy - 0.08, 0.06), 0.032, 0.058, 0.11, Color("#F6CC52"), Vector3(0.0, 0.0, 14.0), 10, 0.58)
			# Big festive crimson velvet bow & ribbon tails at top!
			_sph(root, Vector3(-0.09, cy + ring_r + 0.01, 0.08), 0.085, Vector3(1.25, 0.82, 0.65), Color("#D8423E"), Vector3(0.0, 0.0, 18.0))
			_sph(root, Vector3( 0.09, cy + ring_r + 0.01, 0.08), 0.085, Vector3(1.25, 0.82, 0.65), Color("#D8423E"), Vector3(0.0, 0.0, -18.0))
			_sph(root, Vector3(0.0, cy + ring_r + 0.01, 0.10), 0.052, Vector3.ONE, Color("#F26658"))
			_box(root, Vector3(-0.06, cy + ring_r - 0.10, 0.075), Vector3(0.055, 0.15, 0.025), Color("#C63A36"), Vector3(0.0, 0.0, -16.0))
			_box(root, Vector3( 0.06, cy + ring_r - 0.10, 0.075), Vector3(0.055, 0.15, 0.025), Color("#C63A36"), Vector3(0.0, 0.0, 16.0))
			return true

		"furn_festive_stocking":
			# Iconic L-shaped plush crimson knit winter wall stocking grounded cleanly at minY == 0.0!
			var sy := -0.025
			_cyl(root, Vector3(-0.10, 0.68 + sy, 0.02), 0.042, 0.042, 0.03, Color("#F2C44E"), Vector3(90.0, 0.0, 0.0), 10, 0.45)
			_box(root, Vector3(-0.04, 0.56 + sy, 0.03), Vector3(0.32, 0.15, 0.14), Color("#EFE9DD"))
			_sph(root, Vector3(-0.16, 0.56 + sy, 0.03), 0.078, Vector3(1.0, 1.0, 0.9), Color("#E8E1D4"))
			_sph(root, Vector3( 0.08, 0.56 + sy, 0.03), 0.078, Vector3(1.0, 1.0, 0.9), Color("#E8E1D4"))
			_box(root, Vector3(-0.04, 0.34 + sy, 0.02), Vector3(0.25, 0.34, 0.12), Color("#D84440"))
			_box(root, Vector3(-0.04, 0.36 + sy, 0.082), Vector3(0.24, 0.055, 0.018), Color("#F4C852"))
			_sph(root, Vector3(-0.12, 0.15 + sy, 0.02), 0.125, Vector3(1.0, 1.0, 0.62), Color("#EFE9DD"))
			_box(root, Vector3(0.06, 0.14 + sy, 0.02), Vector3(0.28, 0.21, 0.12), Color("#D84440"))
			_sph(root, Vector3(0.20, 0.14 + sy, 0.02), 0.115, Vector3(1.05, 0.96, 0.62), Color("#EFE9DD"))
			_cyl(root, Vector3(0.08, 0.44 + sy, 0.10), 0.028, 0.052, 0.095, Color("#F6CC52"), Vector3(0.0, 0.0, 14.0), 10, 0.58)
			_sph(root, Vector3(0.07, 0.50 + sy, 0.10), 0.036, Vector3.ONE, Color("#4E9E62"))
			return true

		"furn_festive_sleigh":
			# Carved crimson-and-gold gift sleigh with upturned golden metal runners seated flush on minY == 0.0!
			for rz in [-0.34, 0.34]:
				_box(root, Vector3(-0.04, 0.0325, rz), Vector3(1.26, 0.065, 0.065), Color("#F0C24A"), Vector3.ZERO, Color(0, 0, 0, 0), 0.0, 0.55)
				_box(root, Vector3(0.66, 0.1425, rz), Vector3(0.28, 0.065, 0.065), Color("#F0C24A"), Vector3(0.0, 0.0, 42.0), Color(0, 0, 0, 0), 0.0, 0.55)
				_cyl(root, Vector3(0.75, 0.2425, rz), 0.065, 0.065, 0.065, Color("#F6D468"), Vector3(90.0, 0.0, 0.0), 10, 0.58)
				for sx in [-0.36, 0.32]:
					_cyl(root, Vector3(sx, 0.165, rz), 0.028, 0.030, 0.23, Color("#D8A63C"), Vector3.ZERO, 8, 0.52)
			# Sculpted crimson lacquered sleigh hull with gilded gold side rails & tall curved backrest
			_box(root, Vector3(-0.02, 0.34, 0.0), Vector3(1.12, 0.22, 0.68), Color("#C83E3A"))
			_box(root, Vector3(-0.02, 0.46, -0.31), Vector3(1.14, 0.14, 0.07), Color("#B43430"))
			_box(root, Vector3(-0.02, 0.46,  0.31), Vector3(1.14, 0.14, 0.07), Color("#B43430"))
			_box(root, Vector3(-0.02, 0.54, -0.32), Vector3(1.16, 0.045, 0.08), Color("#F4C852"), Vector3.ZERO, Color(0, 0, 0, 0), 0.0, 0.55)
			_box(root, Vector3(-0.02, 0.54,  0.32), Vector3(1.16, 0.045, 0.08), Color("#F4C852"), Vector3.ZERO, Color(0, 0, 0, 0), 0.0, 0.55)
			# Tall curved gilded backrest at -X & swept dashboard at +X
			_box(root, Vector3(-0.56, 0.62, 0.0), Vector3(0.10, 0.48, 0.72), Color("#C83E3A"), Vector3(0.0, 0.0, 14.0))
			_box(root, Vector3(-0.62, 0.85, 0.0), Vector3(0.12, 0.07, 0.76), Color("#F4C852"), Vector3(0.0, 0.0, 14.0), Color(0, 0, 0, 0), 0.0, 0.55)
			_box(root, Vector3(0.54, 0.50, 0.0), Vector3(0.10, 0.32, 0.70), Color("#C83E3A"), Vector3(0.0, 0.0, -18.0))
			# Festive wrapped gift boxes piled inside the sleigh!
			_box(root, Vector3(-0.24, 0.58, -0.06), Vector3(0.32, 0.28, 0.32), Color("#4A9C62"))
			_box(root, Vector3(-0.24, 0.58, -0.06), Vector3(0.34, 0.30, 0.07), Color("#FAF4E6"))
			_box(root, Vector3(-0.24, 0.58, -0.06), Vector3(0.07, 0.30, 0.34), Color("#FAF4E6"))
			_box(root, Vector3(0.14, 0.56, 0.08), Vector3(0.28, 0.24, 0.28), Color("#64A8D8"))
			_box(root, Vector3(0.14, 0.56, 0.08), Vector3(0.30, 0.26, 0.065), Color("#F2C854"))
			_box(root, Vector3(0.14, 0.56, 0.08), Vector3(0.065, 0.26, 0.30), Color("#F2C854"))
			_box(root, Vector3(-0.08, 0.78, 0.02), Vector3(0.22, 0.18, 0.22), Color("#F4C84E"))
			_box(root, Vector3(-0.08, 0.78, 0.02), Vector3(0.24, 0.20, 0.055), Color("#DC4642"))
			return true

		"furn_gift_pile":
			# Joyful pyramid stack of 5 colorful ribbon-wrapped winter gift boxes!
			# 1) Large crimson base gift box (left-back)
			_box(root, Vector3(-0.18, 0.18, -0.08), Vector3(0.42, 0.34, 0.38), Color("#D84642"))
			_box(root, Vector3(-0.18, 0.18, -0.08), Vector3(0.44, 0.36, 0.08), Color("#F6CC52"))
			_box(root, Vector3(-0.18, 0.18, -0.08), Vector3(0.08, 0.36, 0.40), Color("#F6CC52"))
			# 2) Emerald green base gift box (right)
			_box(root, Vector3(0.22, 0.15, 0.04), Vector3(0.34, 0.28, 0.34), Color("#46985E"), Vector3(0.0, 12.0, 0.0))
			_box(root, Vector3(0.22, 0.15, 0.04), Vector3(0.36, 0.30, 0.07), Color("#FAF4E6"), Vector3(0.0, 12.0, 0.0))
			_box(root, Vector3(0.22, 0.15, 0.04), Vector3(0.07, 0.30, 0.36), Color("#FAF4E6"), Vector3(0.0, 12.0, 0.0))
			# 3) Sky-blue gift box tucked front-left
			_box(root, Vector3(-0.12, 0.12, 0.22), Vector3(0.28, 0.22, 0.24), Color("#5CA6D8"), Vector3(0.0, -14.0, 0.0))
			_box(root, Vector3(-0.12, 0.12, 0.22), Vector3(0.30, 0.24, 0.06), Color("#EE6A64"), Vector3(0.0, -14.0, 0.0))
			_box(root, Vector3(-0.12, 0.12, 0.22), Vector3(0.06, 0.24, 0.26), Color("#EE6A64"), Vector3(0.0, -14.0, 0.0))
			# 4) Warm golden-yellow mid box stacked on top
			_box(root, Vector3(-0.08, 0.46, -0.04), Vector3(0.30, 0.24, 0.28), Color("#F4C44A"), Vector3(0.0, 18.0, 0.0))
			_box(root, Vector3(-0.08, 0.46, -0.04), Vector3(0.32, 0.26, 0.065), Color("#D84642"), Vector3(0.0, 18.0, 0.0))
			_box(root, Vector3(-0.08, 0.46, -0.04), Vector3(0.065, 0.26, 0.30), Color("#D84642"), Vector3(0.0, 18.0, 0.0))
			# 5) Cute lavender top gift box + fluffy red ribbon bow crowning the stack!
			_box(root, Vector3(0.14, 0.39, 0.04), Vector3(0.22, 0.20, 0.22), Color("#9872C0"), Vector3(0.0, -8.0, 0.0))
			_box(root, Vector3(0.14, 0.39, 0.04), Vector3(0.24, 0.22, 0.05), Color("#F6CC52"), Vector3(0.0, -8.0, 0.0))
			_sph(root, Vector3(-0.13, 0.62, -0.04), 0.065, Vector3(1.2, 0.85, 0.85), Color("#DC4642"), Vector3(0.0, 18.0, 20.0))
			_sph(root, Vector3(-0.03, 0.62, -0.04), 0.065, Vector3(1.2, 0.85, 0.85), Color("#DC4642"), Vector3(0.0, 18.0, -20.0))
			return true

		"photo_xueling":
			# Standing tabletop winter keepsake portrait frame with rear easel leg & cute Snowbell reindeer messenger portrait!
			var tilt := Vector3(-14.0, 0.0, 0.0)
			# Rear wooden easel prop leg
			_box(root, Vector3(0.0, 0.22, -0.14), Vector3(0.14, 0.40, 0.035), Color("#7C5234"), Vector3(24.0, 0.0, 0.0))
			# Gilded frost-blue & gold standing portrait frame
			_box(root, Vector3(0.0, 0.28, 0.0), Vector3(0.46, 0.56, 0.055), Color("#6AAAD4"), tilt)
			_box(root, Vector3(0.0, 0.28, 0.015), Vector3(0.40, 0.50, 0.04), Color("#F4C852"), tilt, Color(0, 0, 0, 0), 0.0, 0.52)
			# Starry winter night portrait backdrop
			_box(root, Vector3(0.0, 0.28, 0.032), Vector3(0.34, 0.44, 0.022), Color("#364E7C"), tilt)
			# Snowy ground + golden stars in portrait
			_box(root, Vector3(0.0, 0.11, 0.082), Vector3(0.32, 0.09, 0.016), Color("#EEF4FA"), tilt)
			_sph(root, Vector3(-0.11, 0.44, 0.01), 0.026, Vector3(1.0, 1.0, 0.35), Color("#FFE066"))
			_sph(root, Vector3( 0.11, 0.42, 0.015), 0.022, Vector3(1.0, 1.0, 0.35), Color("#FFE066"))
			# Cute sculpted Snowbell reindeer messenger bust inside frame (fawn head, antlers, red nose & scarf!)
			_sph(root, Vector3(0.0, 0.28, 0.055), 0.105, Vector3(1.05, 1.0, 0.42), Color("#C69462"))
			_box(root, Vector3(0.0, 0.16, 0.075), Vector3(0.18, 0.065, 0.035), Color("#DC4642"), tilt)
			_sph(root, Vector3(0.0, 0.265, 0.095), 0.028, Vector3.ONE, Color("#E44C46"))
			for ax in [-0.075, 0.075]:
				_cyl(root, Vector3(ax, 0.40, 0.035), 0.014, 0.018, 0.12, Color("#6C462E"), Vector3(-14.0, 0.0, -24.0 if ax > 0.0 else 24.0), 6)
				_sph(root, Vector3(ax * 0.55, 0.30, 0.092), 0.018, Vector3.ONE, Color("#2C2630"))
			return true

		"toy_winter_music_box":
			# Iconic Winter Snow-Globe Music Box: walnut & gold music-box plinth, side brass wind-up key & glowing snow globe with tiny pine & star!
			# Stepped dark-walnut & golden-brass round music box base
			_cyl(root, Vector3(0.0, 0.04, 0.0), 0.23, 0.26, 0.08, Color("#5E3C2A"), Vector3.ZERO, 16)
			_cyl(root, Vector3(0.0, 0.13, 0.0), 0.20, 0.22, 0.12, Color("#7A4E34"), Vector3.ZERO, 16)
			_cyl(root, Vector3(0.0, 0.20, 0.0), 0.215, 0.215, 0.035, Color("#F2C44E"), Vector3.ZERO, 16, 0.58)
			# Shiny golden wind-up key protruding from +X side of music box!
			_cyl(root, Vector3(0.24, 0.12, 0.0), 0.018, 0.018, 0.10, Color("#F4C852"), Vector3(0.0, 0.0, 90.0), 8, 0.60)
			_cyl(root, Vector3(0.30, 0.12, 0.0), 0.068, 0.068, 0.024, Color("#F6D466"), Vector3(0.0, 0.0, 90.0), 10, 0.62)
			# Snow-white winter floor disc + miniature evergreen pine tree & golden star inside!
			_cyl(root, Vector3(0.0, 0.23, 0.0), 0.19, 0.19, 0.04, Color("#F6FAFC"), Vector3.ZERO, 14)
			_cyl(root, Vector3(0.0, 0.36, 0.0), 0.02, 0.13, 0.24, Color("#3E8854"), Vector3.ZERO, 10)
			_sph(root, Vector3(0.0, 0.49, 0.0), 0.048, Vector3.ONE, Color("#FFE066"), Vector3.ZERO, Color("#FFD858"), 0.90)
			# Luminous translucent ice-blue snow-globe crystal dome (alpha=0.60 clears 115/255 medoid threshold so full round glass silhouette outlines cleanly!)
			var globe := MeshInstance3D.new()
			var gsm := SphereMesh.new()
			gsm.radius = 0.255
			gsm.height = 0.510
			gsm.radial_segments = 12
			gsm.rings = 8
			globe.mesh = gsm
			globe.position = Vector3(0.0, 0.40, 0.0)
			var gmat := StandardMaterial3D.new()
			gmat.albedo_color = Color(0.74, 0.92, 1.0, 0.60)
			gmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			gmat.roughness = 0.12
			gmat.emission_enabled = true
			gmat.emission = Color("#A8E0F8")
			gmat.emission_energy_multiplier = 0.30
			globe.material_override = gmat
			root.add_child(globe)
			# Crisp white glass specular highlight & drifting snow flecks on globe surface
			_sph(root, Vector3(-0.11, 0.51, 0.18), 0.042, Vector3(1.25, 0.75, 0.5), Color("#FAF8F2"), Vector3(0.0, 0.0, 28.0))
			for sf in [Vector3(0.14, 0.45, 0.17), Vector3(-0.14, 0.38, 0.17), Vector3(0.05, 0.56, 0.16)]:
				_sph(root, sf, 0.024, Vector3.ONE, Color("#FAF8F2"))
			root.set_meta("emissive_glow", true)
			return true

		# ======================================================================
		# 4. NEW YEAR'S EVE (跨年倒计时)
		# ======================================================================
		"furn_nye_noodles":
			# Japanese ceramic donburi bowl of Toshikoshi Soba: indigo bowl, crimson inner rim, golden broth, wavy noodles, scallions, narutomaki & shrimp tempura!
			_cyl(root, Vector3(0.0, 0.03, 0.0), 0.15, 0.13, 0.06, Color("#2E384E"), Vector3.ZERO, 14)
			_cyl(root, Vector3(0.0, 0.14, 0.0), 0.29, 0.17, 0.20, Color("#36425C"), Vector3.ZERO, 16)
			_cyl(root, Vector3(0.0, 0.245, 0.0), 0.30, 0.295, 0.03, Color("#CE4C44"), Vector3.ZERO, 16)
			# Rich golden-amber dashi broth
			_cyl(root, Vector3(0.0, 0.235, 0.0), 0.265, 0.265, 0.025, Color("#C88E46"), Vector3.ZERO, 14)
			# Wavy cream-wheat soba noodle strands coiled visibly on top
			for ni in range(4):
				var nz := -0.09 + float(ni) * 0.06
				_box(root, Vector3(-0.02, 0.258, nz), Vector3(0.32, 0.026, 0.032), Color("#EFE0BC"), Vector3(0.0, float(ni - 1) * 14.0, 0.0))
			# Golden crispy shrimp tempura + pink-white narutomaki fishcake + green scallions!
			_sph(root, Vector3(0.08, 0.285, -0.05), 0.075, Vector3(1.65, 0.68, 0.72), Color("#F0B446"), Vector3(0.0, 24.0, 0.0))
			_box(root, Vector3(0.20, 0.285, -0.09), Vector3(0.065, 0.03, 0.065), Color("#E25444"), Vector3(0.0, 45.0, 0.0))
			_cyl(root, Vector3(-0.11, 0.275, 0.07), 0.065, 0.065, 0.024, Color("#FAF4E6"), Vector3.ZERO, 12)
			_cyl(root, Vector3(-0.11, 0.288, 0.07), 0.032, 0.032, 0.016, Color("#F288A0"), Vector3.ZERO, 10)
			for gx in [-0.02, 0.04, 0.09]:
				_cyl(root, Vector3(gx, 0.274, 0.11), 0.028, 0.028, 0.02, Color("#5CA654"), Vector3.ZERO, 8)
			# Pair of dark lacquered chopsticks resting across bowl rim
			_cyl(root, Vector3(0.02, 0.28, -0.17), 0.012, 0.016, 0.56, Color("#6E442C"), Vector3(0.0, 8.0, 90.0), 6)
			_cyl(root, Vector3(0.02, 0.28, -0.13), 0.012, 0.016, 0.56, Color("#6E442C"), Vector3(0.0, 4.0, 90.0), 6)
			return true

		"furn_new_year_arch":
			# Celebratory Golden New Year Archway with crimson plinths, curved royal-gold span, festive pennants & glowing star!
			for sx in [-0.76, 0.76]:
				_box(root, Vector3(sx, 0.10, 0.0), Vector3(0.38, 0.20, 0.36), Color("#D64840"))
				_cyl(root, Vector3(sx, 0.72, 0.0), 0.13, 0.15, 1.12, Color("#F2C44E"), Vector3.ZERO, 12, 0.55)
				_cyl(root, Vector3(sx, 0.72, 0.0), 0.16, 0.16, 0.10, Color("#D64840"), Vector3.ZERO, 12)
			# Curved festive golden arch crown
			_box(root, Vector3(-0.48, 1.40, 0.0), Vector3(0.58, 0.20, 0.24), Color("#F4C852"), Vector3(0.0, 0.0, 28.0), Color(0, 0, 0, 0), 0.0, 0.55)
			_box(root, Vector3( 0.48, 1.40, 0.0), Vector3(0.58, 0.20, 0.24), Color("#F4C852"), Vector3(0.0, 0.0, -28.0), Color(0, 0, 0, 0), 0.0, 0.55)
			_box(root, Vector3(0.0, 1.56, 0.0), Vector3(0.68, 0.24, 0.28), Color("#F6D466"), Vector3.ZERO, Color(0, 0, 0, 0), 0.0, 0.58)
			# Colorful festive hanging bunting pennants under arch
			var pen_cols := [Color("#EE6A64"), Color("#64C2A6"), Color("#68B0E2"), Color("#EE6A64")]
			for pi in range(4):
				var px := -0.45 + float(pi) * 0.30
				_box(root, Vector3(px, 1.24, 0.06), Vector3(0.16, 0.16, 0.04), pen_cols[pi], Vector3(0.0, 0.0, 45.0))
			# Radiant glowing golden New Year star crest at top!
			_box(root, Vector3(0.0, 1.82, 0.0), Vector3(0.28, 0.28, 0.08), Color("#FFE26A"), Vector3(0.0, 0.0, 45.0), Color("#FFD854"), 1.0)
			_box(root, Vector3(0.0, 1.82, 0.0), Vector3(0.28, 0.28, 0.08), Color("#FFE26A"), Vector3.ZERO, Color("#FFD854"), 1.0)
			root.set_meta("emissive_glow", true)
			return true

		# ======================================================================
		# 5. CHERRY BLOSSOM (樱花祭)
		# ======================================================================
		"furn_blossom_viewing_lantern":
			# Japanese mossy granite garden tōrō stone lantern with warm glowing shoji window & pink sakura blossoms!
			_cyl(root, Vector3(0.0, 0.08, 0.0), 0.28, 0.34, 0.16, Color("#9A968E"), Vector3.ZERO, 8)
			_cyl(root, Vector3(0.0, 0.34, 0.0), 0.10, 0.13, 0.38, Color("#A8A49B"), Vector3.ZERO, 8)
			_cyl(root, Vector3(0.0, 0.56, 0.0), 0.24, 0.18, 0.08, Color("#96928A"), Vector3.ZERO, 8)
			# Glowing warm cream shoji firebox chamber + corner stone pillars
			_box(root, Vector3(0.0, 0.72, 0.0), Vector3(0.24, 0.24, 0.24), Color("#FFE088"), Vector3.ZERO, Color("#FFD068"), 0.95)
			for px in [-0.13, 0.13]:
				for pz in [-0.13, 0.13]:
					_box(root, Vector3(px, 0.72, pz), Vector3(0.055, 0.26, 0.055), Color("#8E8A82"))
			# Wide curved stone pagoda roof + lotus finial
			_cyl(root, Vector3(0.0, 0.90, 0.0), 0.16, 0.38, 0.14, Color("#96928A"), Vector3.ZERO, 8)
			_sph(root, Vector3(0.0, 1.00, 0.0), 0.068, Vector3(1.0, 1.25, 1.0), Color("#A8A49B"))
			# Graceful cherry blossom branch & pink sakura clusters draping across roof and pedestal!
			_cyl(root, Vector3(0.22, 0.52, 0.06), 0.022, 0.032, 0.62, Color("#6C4A36"), Vector3(0.0, 0.0, -18.0), 6)
			_sph(root, Vector3(0.24, 0.88, 0.10), 0.16, Vector3(1.15, 0.85, 1.05), Color("#F8BBD0"))
			_sph(root, Vector3(0.10, 0.96, 0.12), 0.12, Vector3(1.1, 0.8, 1.0), Color("#FCE4EC"))
			_sph(root, Vector3(-0.18, 0.92, 0.16), 0.085, Vector3(1.2, 0.55, 1.0), Color("#F5A6C2"))
			_sph(root, Vector3(-0.20, 0.15, 0.18), 0.075, Vector3(1.2, 0.45, 1.0), Color("#78A85E"))
			root.set_meta("emissive_glow", true)
			return true

		"furn_sakura_petal_pile":
			# Soft organic scattered carpet/drift of layered blush-pink & snow-white cherry blossom petals!
			var petal_specs: Array = [
				[Vector3( 0.00, 0.030,  0.00), Vector3(0.46, 0.05, 0.38), Color("#F7B4CA"), 12.0],
				[Vector3(-0.36, 0.026,  0.18), Vector3(0.34, 0.04, 0.26), Color("#FCE0EA"), -24.0],
				[Vector3( 0.38, 0.026, -0.16), Vector3(0.36, 0.04, 0.28), Color("#F49CB8"), 34.0],
				[Vector3(-0.24, 0.028, -0.34), Vector3(0.30, 0.04, 0.24), Color("#F8C2D4"), -40.0],
				[Vector3( 0.26, 0.028,  0.34), Vector3(0.32, 0.04, 0.25), Color("#FCE4EC"), 22.0],
				[Vector3( 0.06, 0.055,  0.04), Vector3(0.24, 0.04, 0.18), Color("#FCE8F0"), -15.0],
				[Vector3(-0.16, 0.048, -0.06), Vector3(0.20, 0.035, 0.16), Color("#F28EAE"), 48.0],
				[Vector3( 0.18, 0.048, -0.04), Vector3(0.19, 0.035, 0.15), Color("#F9C6D8"), -30.0],
				[Vector3(-0.54, 0.020, -0.08), Vector3(0.18, 0.03, 0.14), Color("#F7B4CA"), 16.0],
				[Vector3( 0.56, 0.020,  0.12), Vector3(0.18, 0.03, 0.14), Color("#FCE0EA"), -28.0],
				[Vector3( 0.02, 0.020, -0.54), Vector3(0.17, 0.03, 0.13), Color("#F49CB8"), 42.0],
				[Vector3(-0.08, 0.020,  0.54), Vector3(0.18, 0.03, 0.14), Color("#F8C2D4"), -18.0],
			]
			for ps in petal_specs:
				var p := ps[0] as Vector3
				var sc := ps[1] as Vector3
				_sph(root, p, 0.50, sc, ps[2] as Color, Vector3(0.0, float(ps[3]), 0.0))
			return true

		# ======================================================================
		# 6. HIGH-IMPACT NON-EVENT SPECIALTY ITEMS (Round Clover Rug, Mermaid Lamp, Dishes)
		# ======================================================================
		"rug_clover_round":
			# Genuine CIRCULAR braided meadow-green clover rug with bold sculpted 4-leaf clover emblem!
			_cyl(root, Vector3(0.0, 0.018, 0.0), 1.04, 1.06, 0.036, Color("#4C8E46"), Vector3.ZERO, 20)
			_cyl(root, Vector3(0.0, 0.025, 0.0), 0.88, 0.88, 0.038, Color("#FAF4E6"), Vector3.ZERO, 20)
			_cyl(root, Vector3(0.0, 0.031, 0.0), 0.74, 0.74, 0.038, Color("#8AD070"), Vector3.ZERO, 20)
			# Crisp 4-leaf clover emblem + stem across the center
			for ci in range(4):
				var ca := float(ci) * TAU / 4.0 + 0.785
				_cyl(root, Vector3(cos(ca) * 0.23, 0.056, sin(ca) * 0.23), 0.20, 0.20, 0.026, Color("#3B803E"), Vector3.ZERO, 12)
			_cyl(root, Vector3(0.0, 0.062, 0.0), 0.09, 0.09, 0.026, Color("#56A654"), Vector3.ZERO, 10)
			_box(root, Vector3(0.04, 0.056, 0.34), Vector3(0.075, 0.026, 0.34), Color("#3B803E"), Vector3(0.0, 14.0, 0.0))
			return true

		"furn_mermaid_lamp":
			# Sculpted coral-pink ribbed open giant seashell cradling a glowing luminous cream pearl on sea-teal base!
			_cyl(root, Vector3(0.0, 0.05, 0.0), 0.24, 0.28, 0.10, Color("#48A8B2"), Vector3.ZERO, 14)
			_cyl(root, Vector3(0.0, 0.11, 0.0), 0.22, 0.24, 0.04, Color("#8CE0DE"), Vector3.ZERO, 14)
			# Bottom fluted coral-pink shell bed
			_sph(root, Vector3(0.0, 0.16, 0.04), 0.24, Vector3(1.18, 0.32, 1.02), Color("#F2A0B8"))
			# Fan-ribbed open upper coral-pink giant scallop shell curving upward behind the pearl!
			for ri in range(-2, 3):
				var ang := float(ri) * 18.0
				var sc_c := Color("#F6B4C8") if (absi(ri) % 2 == 0) else Color("#E88CA8")
				_sph(root, Vector3(sin(deg_to_rad(ang)) * 0.14, 0.36, -0.14), 0.14, Vector3(0.68, 1.55, 0.36), sc_c, Vector3(-24.0, 0.0, -ang))
			# Luminous glowing pearl orb resting in the open shell!
			_sph(root, Vector3(0.0, 0.29, 0.05), 0.145, Vector3.ONE, Color("#FFF8EA"), Vector3.ZERO, Color("#FFF0CC"), 0.85)
			root.set_meta("emissive_glow", true)
			return true

		"dish_baked_potato":
			# Cozy ceramic plate with golden-baked split jacket potato in foil, melting golden butter pat & chopped chives!
			_cyl(root, Vector3(0.0, 0.025, 0.0), 0.29, 0.23, 0.048, Color("#FAF4E6"), Vector3.ZERO, 14)
			_cyl(root, Vector3(0.0, 0.044, 0.0), 0.26, 0.26, 0.018, Color("#D48A4E"), Vector3.ZERO, 14)
			# Crinkled silver foil boat + golden-brown baked potato halves
			_sph(root, Vector3(0.0, 0.105, 0.0), 0.18, Vector3(1.36, 0.56, 0.96), Color("#D2DAE2"), Vector3.ZERO, Color(0, 0, 0, 0), 0.0, 0.45)
			_sph(root, Vector3(0.0, 0.155, -0.05), 0.145, Vector3(1.32, 0.65, 0.65), Color("#B8763C"), Vector3(-16.0, 0.0, 0.0))
			_sph(root, Vector3(0.0, 0.155,  0.05), 0.145, Vector3(1.32, 0.65, 0.65), Color("#B8763C"), Vector3( 16.0, 0.0, 0.0))
			# Fluffy golden potato interior + melting golden butter square + green chives!
			_sph(root, Vector3(0.0, 0.195, 0.0), 0.125, Vector3(1.22, 0.46, 0.68), Color("#F6DF8C"))
			_box(root, Vector3(0.0, 0.245, 0.0), Vector3(0.11, 0.048, 0.095), Color("#F8C844"), Vector3(4.0, 14.0, 6.0))
			for cx in [-0.08, 0.03, 0.09]:
				_box(root, Vector3(cx, 0.255, 0.03 if cx < 0.0 else -0.03), Vector3(0.045, 0.022, 0.032), Color("#58A64E"), Vector3(0.0, 28.0, 0.0))
			return true

		"dish_seafood_ajillo":
			# Dark cast-iron Spanish ajillo skillet pan brimming with golden olive oil, clams, coral shrimp & parsley!
			_cyl(root, Vector3(0.0, 0.055, 0.0), 0.26, 0.23, 0.095, Color("#3E3C46"), Vector3.ZERO, 16, 0.35)
			for hs in [-1.0, 1.0]:
				_box(root, Vector3(hs * 0.29, 0.085, 0.0), Vector3(0.09, 0.032, 0.11), Color("#3E3C46"), Vector3.ZERO, Color(0, 0, 0, 0), 0.0, 0.35)
			# Glistening golden garlic olive oil pool
			_cyl(root, Vector3(0.0, 0.095, 0.0), 0.225, 0.225, 0.024, Color("#E4B444"), Vector3.ZERO, 14)
			# Cute clams + curled coral-pink shrimp + garlic slices + parsley!
			_sph(root, Vector3(-0.09, 0.125, -0.05), 0.075, Vector3(1.15, 0.58, 0.92), Color("#B8A48A"), Vector3(12.0, 24.0, 0.0))
			_sph(root, Vector3( 0.08, 0.125, -0.07), 0.068, Vector3(1.15, 0.58, 0.92), Color("#DFCFAF"), Vector3(-10.0, -32.0, 0.0))
			_sph(root, Vector3( 0.04, 0.132,  0.08), 0.075, Vector3(1.30, 0.62, 0.85), Color("#EE7A5E"), Vector3(0.0, 18.0, 0.0))
			_sph(root, Vector3(-0.08, 0.128,  0.09), 0.068, Vector3(1.25, 0.58, 0.82), Color("#F28E6E"), Vector3(0.0, -28.0, 0.0))
			_cyl(root, Vector3(0.0, 0.12, 0.0), 0.04, 0.04, 0.02, Color("#FAF2DA"), Vector3.ZERO, 8)
			_box(root, Vector3(-0.01, 0.138, 0.02), Vector3(0.085, 0.022, 0.055), Color("#58A64E"), Vector3(0.0, 32.0, 0.0))
			return true

	return false
