extends RefCounted
class_name ValleyPaletteMesh
## Mai Valley v3 · HomeBundle v2 纯色板紧凑量化网格编解码器 (PaletteMeshBlob / mvpm_v1)
## 核心职责:
##   1. 将外部导入或运行时合成的 39x5 调色板网格编码为无贴图、零脚本的紧凑二进制块 (2~6 KB/件)。
##   2. 硬锁单件 <= 1,500 三角面、色带行号 1..38 (严禁落入 row 0 纯黑描边行)、CW 正面绕序对齐与退化三角面剔除。
##   3. 支持 WorkerThreadPool 后台纯数据解码 (decode_surface_arrays) + 主线程 <0.1ms ArrayMesh 提交 (commit_array_mesh)，
##      自带材质槽标记以便无缝汇入 ValleySceneLoader 的 MultiMeshInstance3D 硬件批渲染池。

const MAGIC_BYTES: PackedByteArray = [0x4D, 0x56, 0x50, 0x4D] # "MVPM"
const VERSION: int = 1
const HEADER_BYTES: int = 36
const TRI_BYTES: int = 23
const COLLIDER_BYTES: int = 24
const PLANE_BYTES: int = 20

const MAX_TRIS: int = 1500
const MAX_COLLIDERS: int = 8
const MAX_PLANES: int = 6
const MIN_RAMP_ROW: int = 1
const MAX_RAMP_ROW: int = 38

const SLOT_NAMES: Array[String] = ["palette", "glass", "foliage"]
const MARKER_MAT_NAMES: Dictionary = {
	"palette": "mat_palette",
	"glass": "mat_glass_emissive",
	"foliage": "mat_foliage_wind"
}

static var _marker_mats: Dictionary = {}


static func _get_marker_material(slot_kind: String) -> StandardMaterial3D:
	var sk: String = slot_kind if MARKER_MAT_NAMES.has(slot_kind) else "palette"
	if _marker_mats.has(sk):
		return _marker_mats[sk]
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.resource_name = String(MARKER_MAT_NAMES[sk])
	_marker_mats[sk] = mat
	return mat


static func _glass_mode_to_code(gm: String) -> int:
	match gm:
		"greenhouse":
			return 1
		"sky":
			return 2
		_:
			return 0


static func _code_to_glass_mode(code: int) -> String:
	match code & 0x03:
		1:
			return "greenhouse"
		2:
			return "sky"
		_:
			return "warm"


static func _mount_to_code(m: String) -> int:
	match m:
		"surface":
			return 1
		"wall":
			return 2
		_:
			return 0


static func _code_to_mount(code: int) -> String:
	match code & 0x03:
		1:
			return "surface"
		2:
			return "wall"
		_:
			return "ground"


static func _clamp_finite(v: float, def_v: float, lo: float, hi: float) -> float:
	if not is_finite(v):
		return def_v
	return clampf(v, lo, hi)


static func _parse_vec3_safe(val: Variant, def_v: Vector3) -> Vector3:
	if val is Vector3:
		return val as Vector3
	if val is Array:
		var a: Array = val as Array
		if a.size() >= 3 and (a[0] is int or a[0] is float) and (a[1] is int or a[1] is float) and (a[2] is int or a[2] is float):
			return Vector3(float(a[0]), float(a[1]), float(a[2]))
	return def_v


static func _quantize_u16(val: float, min_v: float, span: float) -> int:
	if span <= 1e-6:
		return 0
	var t: float = clampf((val - min_v) / span, 0.0, 1.0)
	return clampi(int(roundf(t * 65535.0)), 0, 65535)


static func _quantize_i8_norm(c: float) -> int:
	return clampi(int(roundf(clampf(c, -1.0, 1.0) * 127.0)), -127, 127)


static func encode_from_triangles(
	triangles: Array,
	aabb_min_in: Vector3,
	aabb_max_in: Vector3,
	meta: Dictionary = {}
) -> PackedByteArray:
	if triangles.is_empty():
		return PackedByteArray()

	var valid_tris: Array[Dictionary] = []
	for tv in triangles:
		if valid_tris.size() >= MAX_TRIS:
			break
		if not (tv is Dictionary):
			continue
		var td: Dictionary = tv
		var v0: Vector3 = td.get("v0", Vector3.ZERO)
		var v1: Vector3 = td.get("v1", Vector3.ZERO)
		var v2: Vector3 = td.get("v2", Vector3.ZERO)
		var fc: Vector3 = (v2 - v0).cross(v1 - v0)
		if fc.length() <= 1e-6 or not fc.is_finite():
			continue
		var n: Vector3 = td.get("normal", fc.normalized())
		if not n.is_finite() or n.length_squared() < 1e-6:
			n = fc.normalized()
		else:
			n = n.normalized()
		if fc.dot(n) < 0.0:
			var tmp_v: Vector3 = v1
			v1 = v2
			v2 = tmp_v
		valid_tris.append({
			"v0": v0,
			"v1": v1,
			"v2": v2,
			"normal": n,
			"ramp_row": clampi(int(td.get("ramp_row", 2)), MIN_RAMP_ROW, MAX_RAMP_ROW),
			"slot": clampi(int(td.get("slot", 0)), 0, 2),
			"step_col": clampi(int(td.get("step_col", 2)), 0, 4)
		})

	if valid_tris.is_empty():
		return PackedByteArray()

	var min_v: Vector3 = Vector3(
		_clamp_finite(aabb_min_in.x, -0.5, -12.0, 12.0),
		_clamp_finite(aabb_min_in.y, 0.0, -8.0, 12.0),
		_clamp_finite(aabb_min_in.z, -0.5, -12.0, 12.0)
	)
	var max_v: Vector3 = Vector3(
		_clamp_finite(aabb_max_in.x, 0.5, min_v.x + 0.002, 12.0),
		_clamp_finite(aabb_max_in.y, 0.5, min_v.y + 0.002, 12.0),
		_clamp_finite(aabb_max_in.z, 0.5, min_v.z + 0.002, 12.0)
	)
	var span_v: Vector3 = Vector3(
		maxf(max_v.x - min_v.x, 0.002),
		maxf(max_v.y - min_v.y, 0.002),
		maxf(max_v.z - min_v.z, 0.002)
	)

	var cols_in: Array = meta.get("collider_boxes", []) if meta.get("collider_boxes", null) is Array else []
	var planes_in: Array = meta.get("surface_planes", []) if meta.get("surface_planes", null) is Array else []
	var col_cnt: int = mini(cols_in.size(), MAX_COLLIDERS)
	var plane_cnt: int = mini(planes_in.size(), MAX_PLANES)

	var flags: int = _glass_mode_to_code(String(meta.get("glass_mode", "warm")))
	flags |= (_mount_to_code(String(meta.get("mount", "ground"))) << 2)
	if bool(meta.get("is_surface_host", false)):
		flags |= (1 << 4)
	if bool(meta.get("is_wall_host", false)):
		flags |= (1 << 5)
	if bool(meta.get("is_flat_floor", false)):
		flags |= (1 << 6)

	var total_len: int = HEADER_BYTES + valid_tris.size() * TRI_BYTES + col_cnt * COLLIDER_BYTES + plane_cnt * PLANE_BYTES
	var buf: StreamPeerBuffer = StreamPeerBuffer.new()
	buf.big_endian = false
	buf.resize(total_len)
	buf.seek(0)

	buf.put_data(MAGIC_BYTES)
	buf.put_u16(VERSION)
	buf.put_u16(flags)
	buf.put_u16(valid_tris.size())
	buf.put_u8(col_cnt)
	buf.put_u8(plane_cnt)
	buf.put_float(min_v.x)
	buf.put_float(min_v.y)
	buf.put_float(min_v.z)
	buf.put_float(span_v.x)
	buf.put_float(span_v.y)
	buf.put_float(span_v.z)

	for td in valid_tris:
		for vk in ["v0", "v1", "v2"]:
			var pt: Vector3 = td[vk]
			buf.put_u16(_quantize_u16(pt.x, min_v.x, span_v.x))
			buf.put_u16(_quantize_u16(pt.y, min_v.y, span_v.y))
			buf.put_u16(_quantize_u16(pt.z, min_v.z, span_v.z))
		var nv: Vector3 = td["normal"]
		buf.put_8(_quantize_i8_norm(nv.x))
		buf.put_8(_quantize_i8_norm(nv.y))
		buf.put_8(_quantize_i8_norm(nv.z))
		buf.put_u8(int(td["ramp_row"]))
		var slot_step: int = ((int(td["slot"]) & 0x03) << 4) | (int(td["step_col"]) & 0x07)
		buf.put_u8(slot_step)

	for ci in range(col_cnt):
		var cd: Dictionary = cols_in[ci] if cols_in[ci] is Dictionary else {}
		var c_sz: Vector3 = _parse_vec3_safe(cd.get("size", null), span_v)
		var c_ct: Vector3 = _parse_vec3_safe(cd.get("center", null), min_v + span_v * 0.5)
		buf.put_float(_clamp_finite(c_sz.x, 0.2, 0.02, 16.0))
		buf.put_float(_clamp_finite(c_sz.y, 0.2, 0.02, 16.0))
		buf.put_float(_clamp_finite(c_sz.z, 0.2, 0.02, 16.0))
		buf.put_float(_clamp_finite(c_ct.x, 0.0, -12.0, 12.0))
		buf.put_float(_clamp_finite(c_ct.y, 0.1, -8.0, 12.0))
		buf.put_float(_clamp_finite(c_ct.z, 0.0, -12.0, 12.0))

	for pi in range(plane_cnt):
		var pd: Dictionary = planes_in[pi] if planes_in[pi] is Dictionary else {}
		buf.put_float(_clamp_finite(float(pd.get("y", max_v.y)), max_v.y, -4.0, 12.0))
		buf.put_float(_clamp_finite(float(pd.get("min_x", min_v.x)), min_v.x, -12.0, 12.0))
		buf.put_float(_clamp_finite(float(pd.get("max_x", max_v.x)), max_v.x, -12.0, 12.0))
		buf.put_float(_clamp_finite(float(pd.get("min_z", min_v.z)), min_v.z, -12.0, 12.0))
		buf.put_float(_clamp_finite(float(pd.get("max_z", max_v.z)), max_v.z, -12.0, 12.0))

	return buf.data_array


static func encode_from_mesh_instances(mesh_entries: Array, meta: Dictionary = {}) -> PackedByteArray:
	if mesh_entries.is_empty():
		return PackedByteArray()
	var tris: Array[Dictionary] = []
	var min_v: Vector3 = Vector3(9999.0, 9999.0, 9999.0)
	var max_v: Vector3 = Vector3(-9999.0, -9999.0, -9999.0)

	for entry_v in mesh_entries:
		if tris.size() >= MAX_TRIS:
			break
		var mesh: Mesh = null
		var xf: Transform3D = Transform3D.IDENTITY
		var mi_ref: MeshInstance3D = null
		if entry_v is Dictionary:
			var ed: Dictionary = entry_v
			var mv: Variant = ed.get("mesh", null)
			if mv is Mesh:
				mesh = mv as Mesh
			var xfv: Variant = ed.get("transform", Transform3D.IDENTITY)
			if xfv is Transform3D:
				xf = xfv
			var nv_node: Variant = ed.get("node", null)
			if nv_node is MeshInstance3D:
				mi_ref = nv_node as MeshInstance3D
		elif entry_v is MeshInstance3D:
			mi_ref = entry_v as MeshInstance3D
			mesh = mi_ref.mesh
			xf = mi_ref.transform
		elif entry_v is Mesh:
			mesh = entry_v as Mesh
		if mesh == null:
			continue

		var basis_det: float = xf.basis.determinant()
		var flip_winding: bool = basis_det < 0.0
		var has_normal_basis: bool = is_finite(basis_det) and absf(basis_det) > 1e-8
		var normal_basis: Basis = xf.basis.inverse().transposed() if has_normal_basis else Basis.IDENTITY

		for s_idx in range(mesh.get_surface_count()):
			if tris.size() >= MAX_TRIS:
				break
			if mesh is ArrayMesh and (mesh as ArrayMesh).surface_get_primitive_type(s_idx) != Mesh.PRIMITIVE_TRIANGLES:
				continue
			var orig_mat: Material = mi_ref.get_surface_override_material(s_idx) if mi_ref != null else null
			if orig_mat == null:
				orig_mat = mesh.surface_get_material(s_idx)
			var m_name: String = orig_mat.resource_name if orig_mat != null else ""
			if m_name.is_empty() and mesh is ArrayMesh:
				m_name = (mesh as ArrayMesh).surface_get_name(s_idx)
			var slot_code: int = 0
			if "glass" in m_name:
				slot_code = 1
			elif "foliage" in m_name:
				slot_code = 2

			var arr: Array = mesh.surface_get_arrays(s_idx)
			if arr.is_empty() or not (arr[Mesh.ARRAY_VERTEX] is PackedVector3Array):
				continue
			var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
			var norms: PackedVector3Array = arr[Mesh.ARRAY_NORMAL] if (arr[Mesh.ARRAY_NORMAL] is PackedVector3Array) else PackedVector3Array()
			var uvs: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV] if (arr[Mesh.ARRAY_TEX_UV] is PackedVector2Array) else PackedVector2Array()
			var indices: PackedInt32Array = arr[Mesh.ARRAY_INDEX] if (arr[Mesh.ARRAY_INDEX] is PackedInt32Array) else PackedInt32Array()
			var has_idx: bool = not indices.is_empty()
			var t_cnt: int = int(indices.size() / 3) if has_idx else int(verts.size() / 3)

			for ti in range(t_cnt):
				if tris.size() >= MAX_TRIS:
					break
				var i0: int = indices[ti * 3] if has_idx else (ti * 3)
				var i1: int = indices[ti * 3 + 1] if has_idx else (ti * 3 + 1)
				var i2: int = indices[ti * 3 + 2] if has_idx else (ti * 3 + 2)
				var v0: Vector3 = xf * verts[i0]
				var v1: Vector3 = xf * verts[i1]
				var v2: Vector3 = xf * verts[i2]
				if flip_winding:
					var tmp_w: Vector3 = v1
					v1 = v2
					v2 = tmp_w
				for pt in [v0, v1, v2]:
					min_v = min_v.min(pt)
					max_v = max_v.max(pt)
				var raw_n: Vector3 = (normal_basis * norms[i0]) if (has_normal_basis and norms.size() > i0) else (v2 - v0).cross(v1 - v0)
				var n: Vector3 = raw_n.normalized() if (raw_n.is_finite() and raw_n.length_squared() > 1e-8) else (v2 - v0).cross(v1 - v0).normalized()
				var uv0: Vector2 = uvs[i0] if uvs.size() > i0 else Vector2(2.5 / 8.0, 2.5 / 64.0)
				var ramp_row: int = clampi(int(floorf(uv0.y * 64.0)), MIN_RAMP_ROW, MAX_RAMP_ROW)
				var step_col: int = clampi(int(floorf(uv0.x * 8.0)), 0, 4)
				tris.append({
					"v0": v0,
					"v1": v1,
					"v2": v2,
					"normal": n,
					"ramp_row": ramp_row,
					"slot": slot_code,
					"step_col": step_col
				})

	if tris.is_empty():
		return PackedByteArray()
	return encode_from_triangles(tris, min_v, max_v, meta)


static func encode_from_godot_mesh(mesh: Mesh, meta: Dictionary = {}) -> PackedByteArray:
	if mesh == null:
		return PackedByteArray()
	return encode_from_mesh_instances([{"mesh": mesh, "transform": Transform3D.IDENTITY}], meta)


static func decode_surface_arrays(raw_mvpm: PackedByteArray, ramp_row_to_name: Dictionary = {}) -> Dictionary:
	## 100% 线程安全纯数据解码器 (可安全运行于 WorkerThreadPool 后台线程，零 SceneTree/GPU 资源写操作)
	## 预计数各材质槽三角面并预分配唯一引用本地 Packed*Array，消除 CowData O(N^2) 复制 (~103 MiB -> ~144 KiB)。
	if raw_mvpm.size() < HEADER_BYTES:
		return {"ok": false, "reason": "mvpm_too_short"}
	if raw_mvpm[0] != 0x4D or raw_mvpm[1] != 0x56 or raw_mvpm[2] != 0x50 or raw_mvpm[3] != 0x4D:
		return {"ok": false, "reason": "mvpm_bad_magic"}

	var ver: int = raw_mvpm.decode_u16(4)
	if ver != VERSION:
		return {"ok": false, "reason": "mvpm_unsupported_version"}
	var flags: int = raw_mvpm.decode_u16(6)
	var tri_count: int = raw_mvpm.decode_u16(8)
	var col_cnt: int = raw_mvpm.decode_u8(10)
	var plane_cnt: int = raw_mvpm.decode_u8(11)

	if tri_count <= 0 or tri_count > MAX_TRIS:
		return {"ok": false, "reason": "mvpm_tri_count_out_of_budget"}
	if col_cnt > MAX_COLLIDERS or plane_cnt > MAX_PLANES:
		return {"ok": false, "reason": "mvpm_tail_count_out_of_budget"}

	var expected_bytes: int = HEADER_BYTES + tri_count * TRI_BYTES + col_cnt * COLLIDER_BYTES + plane_cnt * PLANE_BYTES
	if raw_mvpm.size() != expected_bytes:
		return {"ok": false, "reason": "mvpm_length_mismatch"}

	var min_x: float = raw_mvpm.decode_float(12)
	var min_y: float = raw_mvpm.decode_float(16)
	var min_z: float = raw_mvpm.decode_float(20)
	var span_x: float = raw_mvpm.decode_float(24)
	var span_y: float = raw_mvpm.decode_float(28)
	var span_z: float = raw_mvpm.decode_float(32)

	if not is_finite(min_x) or not is_finite(min_y) or not is_finite(min_z) or not is_finite(span_x) or not is_finite(span_y) or not is_finite(span_z):
		return {"ok": false, "reason": "mvpm_nan_header"}
	if span_x <= 0.0005 or span_y <= 0.0005 or span_z <= 0.0005 or span_x > 24.0 or span_y > 24.0 or span_z > 24.0:
		return {"ok": false, "reason": "mvpm_invalid_aabb_span"}

	var min_v: Vector3 = Vector3(clampf(min_x, -16.0, 16.0), clampf(min_y, -8.0, 16.0), clampf(min_z, -16.0, 16.0))
	var span_v: Vector3 = Vector3(span_x, span_y, span_z)
	var max_v: Vector3 = min_v + span_v

	# Pass 1: 统计各槽三角面数，用于一次性预分配唯一引用 Packed*Array (零 Dictionary 别名 CoW)
	var c0: int = 0
	var c1: int = 0
	var c2: int = 0
	var count_off: int = HEADER_BYTES + 22
	for _ci_tri in range(tri_count):
		var s_slot: int = clampi((raw_mvpm.decode_u8(count_off) >> 4) & 0x03, 0, 2)
		if s_slot == 0:
			c0 += 1
		elif s_slot == 1:
			c1 += 1
		else:
			c2 += 1
		count_off += TRI_BYTES

	var p_verts := PackedVector3Array()
	var p_norms := PackedVector3Array()
	var p_uvs := PackedVector2Array()
	if c0 > 0:
		p_verts.resize(c0 * 3)
		p_norms.resize(c0 * 3)
		p_uvs.resize(c0 * 3)

	var g_verts := PackedVector3Array()
	var g_norms := PackedVector3Array()
	var g_uvs := PackedVector2Array()
	if c1 > 0:
		g_verts.resize(c1 * 3)
		g_norms.resize(c1 * 3)
		g_uvs.resize(c1 * 3)

	var f_verts := PackedVector3Array()
	var f_norms := PackedVector3Array()
	var f_uvs := PackedVector2Array()
	if c2 > 0:
		f_verts.resize(c2 * 3)
		f_norms.resize(c2 * 3)
		f_uvs.resize(c2 * 3)

	var w0: int = 0
	var w1: int = 0
	var w2: int = 0
	var used_rows: Dictionary = {}
	var accepted_tris: int = 0

	var inv_u16: float = 1.0 / 65535.0
	var sx: float = span_v.x * inv_u16
	var sy: float = span_v.y * inv_u16
	var sz: float = span_v.z * inv_u16
	var mx: float = min_v.x
	var my: float = min_v.y
	var mz: float = min_v.z

	# Pass 2: 直接解码写入局部唯一引用数组
	var off: int = HEADER_BYTES
	for _ti in range(tri_count):
		var v0 := Vector3(
			mx + float(raw_mvpm.decode_u16(off)) * sx,
			my + float(raw_mvpm.decode_u16(off + 2)) * sy,
			mz + float(raw_mvpm.decode_u16(off + 4)) * sz
		)
		var v1 := Vector3(
			mx + float(raw_mvpm.decode_u16(off + 6)) * sx,
			my + float(raw_mvpm.decode_u16(off + 8)) * sy,
			mz + float(raw_mvpm.decode_u16(off + 10)) * sz
		)
		var v2 := Vector3(
			mx + float(raw_mvpm.decode_u16(off + 12)) * sx,
			my + float(raw_mvpm.decode_u16(off + 14)) * sy,
			mz + float(raw_mvpm.decode_u16(off + 16)) * sz
		)

		var nx_raw: int = raw_mvpm.decode_s8(off + 18)
		var ny_raw: int = raw_mvpm.decode_s8(off + 19)
		var nz_raw: int = raw_mvpm.decode_s8(off + 20)
		var ramp_row: int = clampi(raw_mvpm.decode_u8(off + 21), MIN_RAMP_ROW, MAX_RAMP_ROW)
		var slot_step: int = raw_mvpm.decode_u8(off + 22)
		off += TRI_BYTES

		var face_cross: Vector3 = (v2 - v0).cross(v1 - v0)
		var area2: float = face_cross.length()
		if area2 <= 1e-6 or not is_finite(area2):
			continue

		var n_vec := Vector3(float(nx_raw), float(ny_raw), float(nz_raw))
		if n_vec.length_squared() < 1e-4:
			n_vec = face_cross / area2
		else:
			n_vec = n_vec.normalized()
			if face_cross.dot(n_vec) < 0.0:
				var tmp_pt: Vector3 = v1
				v1 = v2
				v2 = tmp_pt

		var slot_idx: int = clampi((slot_step >> 4) & 0x03, 0, 2)
		var step_col: int = clampi(slot_step & 0x07, 0, 4)
		var uv_pt := Vector2((float(step_col) + 0.5) / 8.0, (float(ramp_row) + 0.5) / 64.0)

		if slot_idx == 0:
			p_verts[w0] = v0
			p_verts[w0 + 1] = v1
			p_verts[w0 + 2] = v2
			p_norms[w0] = n_vec
			p_norms[w0 + 1] = n_vec
			p_norms[w0 + 2] = n_vec
			p_uvs[w0] = uv_pt
			p_uvs[w0 + 1] = uv_pt
			p_uvs[w0 + 2] = uv_pt
			w0 += 3
		elif slot_idx == 1:
			g_verts[w1] = v0
			g_verts[w1 + 1] = v1
			g_verts[w1 + 2] = v2
			g_norms[w1] = n_vec
			g_norms[w1 + 1] = n_vec
			g_norms[w1 + 2] = n_vec
			g_uvs[w1] = uv_pt
			g_uvs[w1 + 1] = uv_pt
			g_uvs[w1 + 2] = uv_pt
			w1 += 3
		else:
			f_verts[w2] = v0
			f_verts[w2 + 1] = v1
			f_verts[w2 + 2] = v2
			f_norms[w2] = n_vec
			f_norms[w2 + 1] = n_vec
			f_norms[w2 + 2] = n_vec
			f_uvs[w2] = uv_pt
			f_uvs[w2 + 1] = uv_pt
			f_uvs[w2 + 2] = uv_pt
			w2 += 3

		used_rows[ramp_row] = true
		accepted_tris += 1

	if accepted_tris == 0:
		return {"ok": false, "reason": "mvpm_all_triangles_degenerate"}

	if w0 < p_verts.size():
		p_verts.resize(w0)
		p_norms.resize(w0)
		p_uvs.resize(w0)
	if w1 < g_verts.size():
		g_verts.resize(w1)
		g_norms.resize(w1)
		g_uvs.resize(w1)
	if w2 < f_verts.size():
		f_verts.resize(w2)
		f_norms.resize(w2)
		f_uvs.resize(w2)

	var colliders: Array[Dictionary] = []
	for _ci in range(col_cnt):
		var csx: float = _clamp_finite(raw_mvpm.decode_float(off), span_v.x, 0.02, 16.0)
		var csy: float = _clamp_finite(raw_mvpm.decode_float(off + 4), span_v.y, 0.02, 16.0)
		var csz: float = _clamp_finite(raw_mvpm.decode_float(off + 8), span_v.z, 0.02, 16.0)
		var ccx: float = _clamp_finite(raw_mvpm.decode_float(off + 12), 0.0, -16.0, 16.0)
		var ccy: float = _clamp_finite(raw_mvpm.decode_float(off + 16), span_v.y * 0.5, -8.0, 16.0)
		var ccz: float = _clamp_finite(raw_mvpm.decode_float(off + 20), 0.0, -16.0, 16.0)
		off += COLLIDER_BYTES
		colliders.append({
			"size": Vector3(csx, csy, csz),
			"center": Vector3(ccx, ccy, ccz),
			"rot_deg": Vector3.ZERO,
			"layers": 1
		})

	var planes: Array[Dictionary] = []
	for pi in range(plane_cnt):
		var py: float = snappedf(_clamp_finite(raw_mvpm.decode_float(off), max_v.y, -4.0, 16.0), 0.001)
		var p_min_x: float = snappedf(_clamp_finite(raw_mvpm.decode_float(off + 4), min_v.x, -16.0, 16.0), 0.005)
		var p_max_x: float = snappedf(_clamp_finite(raw_mvpm.decode_float(off + 8), max_v.x, p_min_x + 0.02, 16.0), 0.005)
		var p_min_z: float = snappedf(_clamp_finite(raw_mvpm.decode_float(off + 12), min_v.z, -16.0, 16.0), 0.005)
		var p_max_z: float = snappedf(_clamp_finite(raw_mvpm.decode_float(off + 16), max_v.z, p_min_z + 0.02, 16.0), 0.005)
		off += PLANE_BYTES
		planes.append({
			"id": "top" if pi == 0 else ("plane_%d" % pi),
			"y": py,
			"min_x": p_min_x,
			"max_x": p_max_x,
			"min_z": p_min_z,
			"max_z": p_max_z
		})

	var is_surf_host: bool = ((flags & (1 << 4)) != 0)
	if is_surf_host and planes.is_empty():
		planes.append({
			"id": "top",
			"y": snappedf(max_v.y, 0.001),
			"min_x": snappedf(min_v.x + 0.02, 0.005),
			"max_x": snappedf(max_v.x - 0.02, 0.005),
			"min_z": snappedf(min_v.z + 0.02, 0.005),
			"max_z": snappedf(max_v.z - 0.02, 0.005)
		})

	var surfaces_out: Dictionary = {}
	if w0 > 0:
		var mesh_arr0: Array = []
		mesh_arr0.resize(Mesh.ARRAY_MAX)
		mesh_arr0[Mesh.ARRAY_VERTEX] = p_verts
		mesh_arr0[Mesh.ARRAY_NORMAL] = p_norms
		mesh_arr0[Mesh.ARRAY_TEX_UV] = p_uvs
		surfaces_out["palette"] = mesh_arr0
	if w1 > 0:
		var mesh_arr1: Array = []
		mesh_arr1.resize(Mesh.ARRAY_MAX)
		mesh_arr1[Mesh.ARRAY_VERTEX] = g_verts
		mesh_arr1[Mesh.ARRAY_NORMAL] = g_norms
		mesh_arr1[Mesh.ARRAY_TEX_UV] = g_uvs
		surfaces_out["glass"] = mesh_arr1
	if w2 > 0:
		var mesh_arr2: Array = []
		mesh_arr2.resize(Mesh.ARRAY_MAX)
		mesh_arr2[Mesh.ARRAY_VERTEX] = f_verts
		mesh_arr2[Mesh.ARRAY_NORMAL] = f_norms
		mesh_arr2[Mesh.ARRAY_TEX_UV] = f_uvs
		surfaces_out["foliage"] = mesh_arr2

	var used_ramps: Array[String] = []
	var sorted_rows: Array = used_rows.keys()
	sorted_rows.sort()
	for r_idx in sorted_rows:
		if ramp_row_to_name.has(int(r_idx)):
			used_ramps.append(String(ramp_row_to_name[int(r_idx)]))

	return {
		"ok": true,
		"surfaces": surfaces_out,
		"tri_count": accepted_tris,
		"glass_mode": _code_to_glass_mode(flags & 0x03),
		"mount": _code_to_mount((flags >> 2) & 0x03),
		"is_surface_host": is_surf_host,
		"is_wall_host": ((flags & (1 << 5)) != 0),
		"is_flat_floor": ((flags & (1 << 6)) != 0),
		"aabb": {
			"min": [snappedf(min_v.x, 0.001), snappedf(min_v.y, 0.001), snappedf(min_v.z, 0.001)],
			"max": [snappedf(max_v.x, 0.001), snappedf(max_v.y, 0.001), snappedf(max_v.z, 0.001)],
			"size": [snappedf(span_v.x, 0.001), snappedf(span_v.y, 0.001), snappedf(span_v.z, 0.001)],
			"top_y": snappedf(max_v.y, 0.001)
		},
		"used_ramps": used_ramps,
		"collider_boxes": colliders,
		"surface_planes": planes
	}


static func commit_array_mesh(decoded: Dictionary) -> ArrayMesh:
	if not bool(decoded.get("ok", false)):
		return null
	var surfaces: Dictionary = decoded.get("surfaces", {})
	var mesh: ArrayMesh = ArrayMesh.new()
	var s_idx: int = 0
	for sk in SLOT_NAMES:
		if surfaces.has(sk):
			mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, surfaces[sk])
			mesh.surface_set_name(s_idx, String(MARKER_MAT_NAMES[sk]))
			mesh.surface_set_material(s_idx, _get_marker_material(sk))
			s_idx += 1
	return mesh


static func instantiate_palette_mesh_node(
	catalog: ValleyCatalog,
	mesh: ArrayMesh,
	glass_mode: String,
	remap_dict: Dictionary,
	is_ghost: bool = false
) -> Node3D:
	var root: Node3D = Node3D.new()
	root.name = "PaletteMeshRoot"
	if mesh != null:
		var mi: MeshInstance3D = MeshInstance3D.new()
		mi.name = "PaletteMeshVisual"
		mi.mesh = mesh
		for s_idx in range(mesh.get_surface_count()):
			var orig_mat: Material = mesh.surface_get_material(s_idx)
			var m_name: String = orig_mat.resource_name if orig_mat != null else ""
			var slot_kind: String = "palette"
			if "glass" in m_name:
				slot_kind = "glass"
			elif "foliage" in m_name:
				slot_kind = "foliage"
			if catalog != null:
				mi.set_surface_override_material(s_idx, catalog.get_surface_material(slot_kind, glass_mode, remap_dict, is_ghost))
		root.add_child(mi)
	return root
