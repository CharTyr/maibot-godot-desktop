extends RefCounted
## 每件资产单独收集到同一坐标系。只在构建验收时检查，游戏运行时不改网格或材质。

const PLANE_EPS := 0.00001
const MIN_AREA := 0.0001 # 1 cm²，约为默认视口一个像素面积的 1/39

class Face:
	var normal: Vector3
	var distance: float
	var vertices: PackedVector3Array
	var surface: int
	var uv: Vector2

var _vertices := PackedVector3Array()
var _faces: Array[Face] = []
var _tree := TriangleMesh.new()


func add_triangle(a: Vector3, b: Vector3, c: Vector3, surface: int, uv: Vector2) -> void:
	var vertices := PackedVector3Array([a, b, c])
	_vertices.append_array(vertices)
	var normal := (c - a).cross(b - a)
	if normal.length() < MIN_AREA * 2.0:
		return
	var face := Face.new()
	face.normal = normal.normalized()
	face.distance = face.normal.dot(a)
	face.vertices = vertices
	face.surface = surface
	face.uv = uv
	_faces.append(face)


func _visible(point: Vector3, normal: Vector3) -> bool:
	# 从重叠面向外采样上仰、水平与下俯俯仰环，排除被台面、外壳或 y=0 贴地底面完全遮蔽的内部接缝。
	if normal.y < -0.95 and absf(point.y) <= 0.002:
		return false
	var pitches: Array[float] = [0.6, 0.0, -0.6]
	for pitch in pitches:
		var min_dot: float = 0.1 if pitch > 0.0 else 0.35
		for i in 24:
			var yaw := TAU * i / 24.0
			var ray := Vector3(sin(yaw), pitch, cos(yaw)).normalized()
			if normal.dot(ray) > min_dot and _tree.intersect_ray(point + ray * 0.0002, ray).is_empty():
				return true
	return false


func _project(face: Face, u: int, v: int) -> PackedVector2Array:
	var polygon := PackedVector2Array()
	for p in face.vertices:
		polygon.append(Vector2(p[u], p[v]))
	return polygon


func _overlap(a: Face, b: Face) -> Dictionary:
	if a.surface == b.surface and a.uv.is_equal_approx(b.uv):
		return {}
	if a.normal.dot(b.normal) < 0.999999:
		return {}
	for p in b.vertices:
		if absf(a.normal.dot(p) - a.distance) > PLANE_EPS:
			return {}
	# 沿主轴投影保留最大面积，斜面同样参与检查。
	var axis := a.normal.abs().max_axis_index()
	var u := (axis + 1) % 3
	var v := (axis + 2) % 3
	for polygon in Geometry2D.intersect_polygons(_project(a, u, v), _project(b, u, v)):
		var center := Vector2.ZERO
		var area := 0.0
		for i in polygon.size():
			center += polygon[i]
			area += (polygon[i - 1] - polygon[0]).cross(polygon[i] - polygon[0])
		area = absf(area / (2.0 * a.normal[axis]))
		if area < MIN_AREA:
			continue
		center /= polygon.size()
		var samples := PackedVector2Array([center])
		for corner in polygon:
			samples.append(center.lerp(corner, 0.75))
		for sample in samples:
			var point := Vector3.ZERO
			point[u] = sample.x
			point[v] = sample.y
			point[axis] = (a.distance - a.normal.dot(point)) / a.normal[axis]
			if _visible(point, a.normal):
				return {"point": point, "normal": a.normal, "area": area}
	return {}


func find_conflict() -> Dictionary:
	if _vertices.is_empty():
		return {"error": "missing triangle geometry"}
	if _faces.size() < 2:
		return {}
	if not _tree.create_from_faces(_vertices):
		return {"error": "invalid triangle mesh"}
	_faces.sort_custom(func(a: Face, b: Face) -> bool: return a.distance < b.distance)
	for i in _faces.size():
		var a := _faces[i]
		for j in range(i + 1, _faces.size()):
			var b := _faces[j]
			if b.distance - a.distance > 0.001:
				break
			var hit := _overlap(a, b)
			if not hit.is_empty():
				return hit
	return {}
