extends RefCounted
## Mai Valley Voxel Character · Geometry & Direct Painting Shared Oriented Texture Rectangles.
const P = preload("res://scripts/voxel_character/voxel_patterns.gd")
# Exact 1/8 m per voxel = 2.000 game px/voxel = 1.000 game px per texture pixel at 16.0 px/m!
const UNIT_M := 0.125

var st := SurfaceTool.new()
var faces: Array = []
var size := Vector2.ONE
var layer := ""


func _init(key: String) -> void:
	layer = key
	size = Vector2(P.SIZES.get(key, Vector2i.ONE))
	st.begin(Mesh.PRIMITIVE_TRIANGLES)


func plane(center: Vector3, h: Vector3, v: Vector3, n: Vector3, part: String, side: int, r: Rect2i, tint := Color.WHITE, xf := Transform3D.IDENTITY) -> void:
	var p_raw := (center - (h + v) * 0.5) * UNIT_M
	var h_raw := h * UNIT_M
	var v_raw := v * UNIT_M
	var p := xf * p_raw
	var h_m := xf.basis * h_raw
	var v_m := xf.basis * v_raw
	var n_xf := (xf.basis * n).normalized()
	var tex := (Vector2(r.position) + Vector2(0.005, 0.005)) / size
	var span := (Vector2(r.size) - Vector2(0.01, 0.01)) / size
	var order: Array = [0, 1, 3, 0, 3, 2] if v_m.cross(h_m).dot(n_xf) > 0.0 else [0, 3, 1, 0, 2, 3]
	for j_v in order:
		var j: int = int(j_v)
		var x := float(j % 2)
		var y := float(int(j / 2))
		st.set_normal(n_xf)
		st.set_color(tint)
		st.set_uv(tex + span * Vector2(x, y))
		st.add_vertex(p + h_m * x + v_m * y)
	faces.append([p, h_m, v_m, n_xf, part, side, r])


func box(c: Vector3, sz: Vector3, part: String, tint := Color.WHITE, patch := Rect2i(), xf := Transform3D.IDENTITY) -> void:
	var x := Vector3.RIGHT * sz.x
	var y := Vector3.DOWN * sz.y
	var z := Vector3.BACK * sz.z
	var right: Array[Vector3] = [x, -x, -z, z, x, x]
	var down: Array[Vector3] = [y, y, y, y, z, -z]
	var d: Array[Vector3] = [z, -z, x, -x, -y, y]
	for s in 6:
		var r := patch if patch.has_area() else (Rect2i(0, 0, 1, 1) if layer.is_empty() else P.rect(layer, part, s))
		var ink := tint
		if layer.is_empty():
			if s == 4:
				ink = tint.lightened(0.1)
			elif s == 5:
				ink = tint.darkened(0.16)
			elif s != 0:
				ink = tint.darkened(0.07)
		plane(c + d[s] * 0.5, right[s], down[s], d[s].normalized(), part, 0 if layer == "hair" else s, r, ink, xf)


func attach(parent: Node3D, mat: Material, title: String) -> MeshInstance3D:
	if faces.is_empty():
		return null
	var node := MeshInstance3D.new()
	node.name = title
	node.mesh = st.commit()
	node.material_override = mat
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	node.set_meta("faces", faces)
	node.set_meta("sheet", layer)
	parent.add_child(node)
	return node


static func pick(nodes: Array, images: Dictionary, ray: Vector3, dir: Vector3) -> Dictionary:
	var best := INF
	var hit: Dictionary = {}
	for node_v in nodes:
		var node := node_v as MeshInstance3D
		if node == null or not is_instance_valid(node) or not node.is_visible_in_tree():
			continue
		if node.mesh == null or not node.has_meta("faces"):
			continue
		var inv := node.global_transform.affine_inverse()
		var o := inv * ray
		var d := inv.basis * dir
		if node.mesh.get_aabb().grow(0.0001).intersects_ray(o, d) == null:
			continue
		var key := String(node.get_meta("sheet", ""))
		var f_list: Array = node.get_meta("faces")
		for f_v in f_list:
			var f: Array = f_v
			var n: Vector3 = f[3]
			var dot_v := n.dot(d)
			if dot_v >= -0.000001:
				continue
			var a: Vector3 = f[0]
			var t := n.dot(a - o) / dot_v
			if t < 0.0 or t >= best:
				continue
			var q := o + d * t - a
			var h: Vector3 = f[1]
			var v: Vector3 = f[2]
			var u := q.dot(h) / h.length_squared()
			var w := q.dot(v) / v.length_squared()
			if u < 0.0 or u >= 1.0 or w < 0.0 or w >= 1.0:
				continue
			var r: Rect2i = f[6]
			var pixel := r.position + Vector2i(Vector2(0.005, 0.005) + Vector2(u, w) * (Vector2(r.size) - Vector2(0.01, 0.01)))
			if not key.is_empty():
				var img: Image = images.get(key) as Image
				if img == null or pixel.x < 0 or pixel.y < 0 or pixel.x >= img.get_width() or pixel.y >= img.get_height():
					continue
				if img.get_pixelv(pixel).a < 0.5:
					continue
			best = t
			hit = {"key": key, "part": String(f[4]), "side": int(f[5]), "pixel": pixel, "node": node}
	return hit
